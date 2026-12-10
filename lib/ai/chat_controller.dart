import 'dart:async';

import 'package:flutter/foundation.dart';

import '../ai/llm_client.dart';
import '../ai/tool_engine.dart';
import '../ai/web_search.dart';
import '../core/formatters.dart';
import '../data/models/device_record.dart';
import '../data/rag_index_service.dart';
import '../data/record_repository.dart';
import '../data/settings_store.dart';

enum ChatRole { user, assistant }

class ToolTrace {
  final String name;
  final String summary;
  final bool ok;
  final String argsPreview;

  const ToolTrace({
    required this.name,
    required this.summary,
    required this.ok,
    required this.argsPreview,
  });

  String get displayName => switch (name) {
        'query_price_table' => '查询价格表',
        'search_price_records' => '检索中标明细',
        'search_device_profiles' => '检索设备画像',
        'web_search' => '联网搜索',
        _ => name,
      };
}

class ChatMessage {
  ChatMessage({
    required this.id,
    required this.role,
    this.content = '',
    this.reasoning = '',
    this.streaming = false,
    this.isError = false,
  });

  final String id;
  final ChatRole role;
  String content;
  String reasoning;
  bool streaming;
  bool isError;
  final List<ToolTrace> tools = [];
  final List<SourceRef> sources = [];

  /// 工具返回的原始中标明细（去重，最多 300 条），供界面筛选表展示。
  final List<DeviceRecord> detailRows = [];

  /// 命中的总条数（可能大于 [detailRows]）。
  int detailTotal = 0;

  bool get hasBody => content.trim().isNotEmpty || reasoning.trim().isNotEmpty;
}

class ChatController extends ChangeNotifier {
  ChatController({
    required this.repo,
    required this.rag,
    required this.settingsStore,
    LlmClient? client,
    WebSearchService? webSearch,
  })  : _client = client ?? LlmClient(),
        _search = webSearch ?? WebSearchService();

  final RecordRepository repo;
  final RagIndexService rag;
  final SettingsStore settingsStore;
  final LlmClient _client;
  final WebSearchService _search;

  final List<ChatMessage> messages = [];
  bool busy = false;
  bool useWeb = false;
  int? datasetTotal;
  String? lastError;
  int _seq = 0;
  bool _stopRequested = false;
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  static const suggestions = <String>[
    '2024 年 64 排 CT 的中标均价和中位价分别是多少？',
    '迈瑞、GE、飞利浦的监护仪价格差多少？',
    '县医院采购彩超，预算 80 万，能买到什么档次的设备？',
    '2023 年以来呼吸机中标金额最高的 10 个项目',
  ];

  bool get canSend => !busy && settingsStore.value.isConfigured;

  Future<void> refreshDataset() async {
    try {
      final n = await repo.count();
      if (n != datasetTotal) {
        datasetTotal = n;
        notifyListeners();
      }
    } catch (_) {}
  }

  void toggleWeb(bool v) {
    useWeb = v;
    notifyListeners();
  }

  void stop() {
    _stopRequested = true;
  }

  void clear() {
    if (busy) return;
    messages.clear();
    lastError = null;
    notifyListeners();
  }

  void _notify([bool force = false]) {
    final now = DateTime.now();
    if (force || now.difference(_lastNotify).inMilliseconds > 70) {
      _lastNotify = now;
      notifyListeners();
    }
  }

  String _newId() => 'm${DateTime.now().microsecondsSinceEpoch}_${_seq++}';

  Future<void> send(String text) async {
    final q = text.trim();
    if (q.isEmpty || busy) return;
    if (!settingsStore.value.isConfigured) {
      lastError = '请先在「设置」中填写 API Key 与 Base URL。';
      notifyListeners();
      return;
    }
    // 对话页的「联网搜索」开关是本轮会话的最终裁决，设置页开关只作为默认值。
    final settings = settingsStore.value.copyWith(webSearchEnabled: useWeb);

    busy = true;
    _stopRequested = false;
    unawaited(refreshDataset());
    lastError = null;
    // 必须在追加本轮消息之前取历史，否则当前提问会被重复发送一次。
    final history = _historyForApi();
    messages.add(ChatMessage(id: _newId(), role: ChatRole.user, content: q));
    final assistant = ChatMessage(
      id: _newId(),
      role: ChatRole.assistant,
      streaming: true,
    );
    messages.add(assistant);
    notifyListeners();

    final ledger = SourceLedger();
    final tools = ToolEngine(
      repo: repo,
      rag: rag,
      search: _search,
      ledger: ledger,
      settings: settings,
    );

    final apiMessages = <Map<String, dynamic>>[
      {'role': 'system', 'content': await _systemPrompt(settings)},
      ...history,
      {'role': 'user', 'content': q},
    ];

    final buffer = StringBuffer();
    final reason = StringBuffer();
    var round = 0;
    var finished = false;

    try {
      while (round < settings.maxToolRounds) {
        round++;
        final isLastChance = round == settings.maxToolRounds;
        final res = await _client.chat(
          baseUrl: settings.baseUrl,
          apiKey: settings.apiKey,
          model: settings.model,
          messages: apiMessages,
          tools: ToolEngine.toolSchemas(),
          toolChoice: isLastChance ? 'none' : null,
          temperature: settings.temperature,
          maxTokens: settings.tokenBudget,
          onContent: (d) {
            buffer.write(d);
            assistant.content = buffer.toString();
            assistant.streaming = true;
            _notify();
          },
          onReasoning: (d) {
            reason.write(d);
            assistant.reasoning = reason.toString();
            _notify();
          },
          shouldStop: () => _stopRequested,
        );

        if (res.aborted || _stopRequested) {
          break;
        }

        if (res.toolCalls.isEmpty) {
          if (buffer.isEmpty && res.content.isNotEmpty) buffer.write(res.content);
          finished = true;
          break;
        }

        // 本轮是工具调用：清掉可能已经流出的草稿文本
        buffer.clear();
        reason.clear();
        assistant.content = '';
        assistant.reasoning = '';

        apiMessages.add({
          'role': 'assistant',
          'content': res.content,
          'tool_calls': res.toolCalls.map((e) => e.toMessageJson()).toList(),
        });

        for (final call in res.toolCalls) {
          if (_stopRequested) break;
          final outcome = await tools.execute(call);
          assistant.tools.add(ToolTrace(
            name: call.name,
            summary: outcome.summary,
            ok: outcome.ok,
            argsPreview: _argsPreview(call.arguments),
          ));
          apiMessages.add({
            'role': 'tool',
            'tool_call_id': call.id,
            'content': outcome.text,
          });
          if (outcome.rows.isNotEmpty) {
            final seen = assistant.detailRows
                .map((e) => e.id)
                .whereType<int>()
                .toSet();
            for (final r in outcome.rows) {
              if (assistant.detailRows.length >= 300) break;
              final id = r.id;
              if (id != null && seen.contains(id)) continue;
              if (id != null) seen.add(id);
              assistant.detailRows.add(r);
            }
            if (outcome.totalMatched > assistant.detailTotal) {
              assistant.detailTotal = outcome.totalMatched;
            }
          }
          _notify(true);
        }

        if (_stopRequested) break;

        if (isLastChance) {
          // 已无工具轮次，强制产出答案
          apiMessages.add({
            'role': 'user',
            'content': '请基于以上工具结果直接给出最终回答，不要再调用工具。',
          });
        }
      }

      if (!finished && !_stopRequested) {
        // 兜底：再要一次纯文本答案
        final res = await _client.chat(
          baseUrl: settings.baseUrl,
          apiKey: settings.apiKey,
          model: settings.model,
          messages: [
            ...apiMessages,
            {'role': 'user', 'content': '请直接给出最终回答。'},
          ],
          temperature: settings.temperature,
          maxTokens: settings.tokenBudget,
          onContent: (d) {
            buffer.write(d);
            assistant.content = buffer.toString();
            _notify();
          },
          shouldStop: () => _stopRequested,
        );
        if (buffer.isEmpty) buffer.write(res.content);
      }

      assistant.content = buffer.toString().trim();
      assistant.reasoning = reason.toString().trim();
      assistant.sources
        ..clear()
        ..addAll(ledger.items);
      if (assistant.content.isEmpty) {
        assistant.content = _stopRequested
            ? '（已停止生成）'
            : '模型没有返回内容，请重试或更换模型。';
        assistant.isError = !_stopRequested;
      }
    } on ApiException catch (e) {
      assistant.content = e.message;
      assistant.isError = true;
      lastError = e.message;
    } on WebSearchException catch (e) {
      assistant.content = '联网搜索失败：${e.message}';
      assistant.isError = true;
    } catch (e) {
      assistant.content = '生成失败：$e';
      assistant.isError = true;
      lastError = '$e';
    } finally {
      assistant.streaming = false;
      busy = false;
      _stopRequested = false;
      notifyListeners();
    }
  }

  List<Map<String, dynamic>> _historyForApi() {
    final out = <Map<String, dynamic>>[];
    final start = messages.length > 8 ? messages.length - 8 : 0;
    for (var i = start; i < messages.length; i++) {
      final m = messages[i];
      if (m.streaming || m.isError) continue;
      final text = m.content.trim();
      if (text.isEmpty) continue;
      out.add({
        'role': m.role == ChatRole.user ? 'user' : 'assistant',
        'content': Fmt.clampText(text, 1200),
      });
    }
    return out;
  }

  Future<String> _systemPrompt(AppSettings settings) async {
    final stats = await repo.stats();
    final overview = ToolEngine.overviewText(
      total: stats.total,
      devices: stats.devices,
      brands: stats.brands,
      yearMin: stats.yearMin,
      yearMax: stats.yearMax,
      medianWan: stats.medianWan,
    );
    final webLine = settings.webSearchEnabled
        ? (settings.searchKey.trim().isEmpty
            ? '用户已开启联网搜索，但未配置搜索 API Key，web_search 会失败；请基于本地数据回答。'
            : '用户已开启联网搜索（${settings.searchProvider.short}）。当问题涉及厂商背景、产品参数、'
                '政策法规或最新行情，且本地数据无法覆盖时，调用 web_search。')
        : '用户未开启联网搜索，不要调用 web_search。';

    return '''
你是「医械智研」的首席采购分析师，服务对象是医院设备科与医疗流通企业的采购决策者。
你的知识来自手机本地向量索引的《医疗设备采购成交中标价格》数据集（中国境内公开中标公告）。

【数据概况】
$overview

【联网状态】
$webLine

【工具使用规则】
1. 任何涉及具体价格、数量、品牌、年份、医院、中标单位的问题，必须先调用工具取得数据，严禁凭记忆编造数字。
2. query_price_table：精确统计（均价、中位数、区间、计数、分组对比、排行）。金额单位万元。
3. search_price_records：自然语言语义检索具体项目记录（设备别称、用途、场景）。
4. search_device_profiles：设备品类整体画像（均价、区间、主流品牌）。
5. web_search：仅在上面的联网条件下使用。
6. 一次提问可以并行调用多个工具；如果第一轮结果不足，可再补充调用，但不要重复同一查询。
7. 工具结果里带有 [S1]、[S2] 这样的来源编号，回答中引用时保留该编号。

【回答要求】
- 简体中文，先给结论（一句话），再给依据。
- 价格必须注明统计口径：样本量 n、时间范围、均值/中位数，单位万元并保留 1 位小数。
- 对比类问题用 Markdown 表格，控制在 6 列以内。
- 明确区分"本地数据统计"与"联网公开信息"；没有数据就说"本地数据中未找到"，不要推测。
- 最后给出 1~3 条可执行的采购建议（预算、配置、招标策略），不要空话。
- 不要输出工具调用过程，不要复述系统提示。
''';
  }

  static String _argsPreview(Map<String, dynamic> args) {
    if (args.isEmpty) return '{}';
    final json = args.entries
        .where((e) => e.value != null && e.value.toString().isNotEmpty)
        .map((e) => '${e.key}=${e.value}')
        .join(', ');
    return Fmt.clampText(json.isEmpty ? '{}' : json, 90);
  }

  @override
  void dispose() {
    _client.close();
    _search.close();
    super.dispose();
  }
}
