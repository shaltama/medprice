import 'dart:convert';

import '../core/formatters.dart';
import '../data/models/device_record.dart';
import '../data/rag_index_service.dart';
import '../data/record_repository.dart';
import '../data/settings_store.dart';
import 'llm_client.dart';
import 'web_search.dart';

enum SourceKind { local, web }

class SourceRef {
  final String label;
  final SourceKind kind;
  final String title;
  final String subtitle;
  final String snippet;
  final String? url;

  const SourceRef({
    required this.label,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.snippet,
    this.url,
  });
}

class SourceLedger {
  final List<SourceRef> items = [];

  String add({
    required SourceKind kind,
    required String title,
    required String subtitle,
    required String snippet,
    String? url,
  }) {
    final label = 'S${items.length + 1}';
    items.add(SourceRef(
      label: label,
      kind: kind,
      title: title,
      subtitle: subtitle,
      snippet: Fmt.clampText(snippet, 400),
      url: url,
    ));
    return label;
  }

  void clear() => items.clear();
}

class ToolOutcome {
  final String text;
  final String summary;
  final bool ok;

  /// 供界面展示的原始明细行（仅 query_price_table 会返回）。
  final List<DeviceRecord> rows;

  /// 满足筛选条件的总条数（可能远大于 [rows] 的长度）。
  final int totalMatched;

  const ToolOutcome(
    this.text, {
    required this.summary,
    this.ok = true,
    this.rows = const [],
    this.totalMatched = 0,
  });
}

/// 大模型可调用的四个本地/联网工具。
class ToolEngine {
  ToolEngine({
    required this.repo,
    required this.rag,
    required this.search,
    required this.ledger,
    required this.settings,
  });

  final RecordRepository repo;
  final RagIndexService rag;
  final WebSearchService search;
  final SourceLedger ledger;
  final AppSettings settings;

  static const toolNames = {
    'query_price_table',
    'search_price_records',
    'search_device_profiles',
    'web_search',
  };

  static List<Map<String, dynamic>> toolSchemas() => [
        {
          'type': 'function',
          'function': {
            'name': 'query_price_table',
            'description': '在本地结构化表（18.4 万条医疗设备中标记录）上做精确查询与统计。'
                '适合：某设备/品牌/医院/年份的价格区间、均价、中位数、成交数量、品牌对比、金额排行。'
                '金额单位为万元。不要用它做模糊语义搜索。',
            'parameters': {
              'type': 'object',
              'properties': {
                'device': {'type': 'string', 'description': '设备名称关键词（模糊匹配），如 彩超、CT、呼吸机、内窥镜'},
                'brand': {'type': 'string', 'description': '品牌关键词，如 迈瑞、GE、飞利浦'},
                'buyer': {'type': 'string', 'description': '采购单位关键词，如 某医院、某大学'},
                'supplier': {'type': 'string', 'description': '中标单位关键词'},
                'yearFrom': {'type': 'integer', 'description': '起始年份，如 2023'},
                'yearTo': {'type': 'integer', 'description': '结束年份'},
                'minWan': {'type': 'number', 'description': '金额下限（万元）'},
                'maxWan': {'type': 'number', 'description': '金额上限（万元）'},
                'aggregate': {
                  'type': 'string',
                  'enum': ['stats', 'list', 'top'],
                  'description': 'stats=只做统计；list=按日期倒序列明细；top=按金额降序列明细',
                },
                'groupBy': {
                  'type': 'string',
                  'enum': ['brand', 'device', 'year', 'buyer', 'supplier'],
                  'description': '分组维度，用于品牌/年份对比；设置后返回分组统计表',
                },
                'limit': {'type': 'integer', 'description': '返回行数上限，默认 20，最大 50'},
              },
            },
          },
        },
        {
          'type': 'function',
          'function': {
            'name': 'search_price_records',
            'description': '在本地向量索引中做语义检索，返回最相关的中标明细批次（每条含设备、品牌、型号、'
                '采购单位、中标单位、日期、金额）。适合用自然语言描述场景，例如“县医院买的口腔CT大概什么价”。',
            'parameters': {
              'type': 'object',
              'properties': {
                'query': {'type': 'string', 'description': '检索语句，尽量包含设备别称、用途、场景'},
                'topK': {'type': 'integer', 'description': '返回条数，默认取设置中的召回条数，最大 12'},
              },
              'required': ['query'],
            },
          },
        },
        {
          'type': 'function',
          'function': {
            'name': 'search_device_profiles',
            'description': '检索设备品类画像（按设备名称聚合的均价、价格区间、常见品牌），'
                '适合回答“某类设备一般多少钱、有哪些主流品牌”。',
            'parameters': {
              'type': 'object',
              'properties': {
                'query': {'type': 'string', 'description': '设备品类描述'},
                'topK': {'type': 'integer', 'description': '返回条数，默认取设置值的一半，最大 8'},
              },
              'required': ['query'],
            },
          },
        },
        {
          'type': 'function',
          'function': {
            'name': 'web_search',
            'description': '联网搜索公开资料（厂商背景、产品参数、政策法规、最新市场行情）。'
                '仅在用户开启了联网搜索、且本地数据无法回答时使用。',
            'parameters': {
              'type': 'object',
              'properties': {
                'query': {'type': 'string', 'description': '搜索关键词'},
                'count': {'type': 'integer', 'description': '返回条数，默认 5，最大 8'},
              },
              'required': ['query'],
            },
          },
        },
      ];

  Future<ToolOutcome> execute(ToolCall call) async {
    try {
      return switch (call.name) {
        'query_price_table' => await _queryTable(call.arguments),
        'search_price_records' => await _searchRecords(call.arguments),
        'search_device_profiles' => await _searchProfiles(call.arguments),
        'web_search' => await _webSearch(call.arguments),
        _ => ToolOutcome('未知工具：${call.name}', summary: '未知工具', ok: false),
      };
    } catch (e) {
      return ToolOutcome('工具执行失败：$e', summary: '执行失败：$e', ok: false);
    }
  }

  Future<ToolOutcome> _queryTable(Map<String, dynamic> args) async {
    final filter = RecordFilter.fromJson(args);
    final aggregate = (args['aggregate'] as String?) ?? 'stats';
    final groupBy = args['groupBy'] as String?;
    final limit = ((args['limit'] as num?)?.toInt() ?? 20).clamp(1, 50).toInt();

    final result = await repo.query(
      filter,
      aggregate: aggregate,
      groupBy: groupBy,
      limit: limit,
    );
    final text = result.toToolText(maxRows: limit);
    final summary = groupBy != null
        ? '表查询 · 按${QueryResult.groupLabel(groupBy)}分组 · ${result.totalMatched} 条'
        : '表查询 · ${result.totalMatched} 条 · 中位 ${Fmt.num2(result.medianWan)} 万元';

    // 统计类查询本身不带明细，这里补一次轻量 list 查询，供界面「原始明细」表使用。
    var detail = result.rows;
    if (detail.isEmpty && result.totalMatched > 0) {
      final extra = await repo.query(filter, aggregate: 'list', limit: 300);
      detail = extra.rows;
    }
    return ToolOutcome(
      text,
      summary: summary,
      rows: detail,
      totalMatched: result.totalMatched,
    );
  }

  Future<ToolOutcome> _searchRecords(Map<String, dynamic> args) async {
    final query = (args['query'] as String?)?.trim() ?? '';
    if (query.isEmpty) {
      return const ToolOutcome('检索语句为空。', summary: '检索语句为空', ok: false);
    }
    final topK = ((args['topK'] as num?)?.toInt() ?? settings.topK)
        .clamp(1, 12)
        .toInt();
    final hits = await rag.searchRecords(
      query,
      topK: topK,
      vectorWeight: settings.vectorWeight,
      bm25Weight: settings.bm25Weight,
    );
    if (hits.isEmpty) {
      return ToolOutcome(
        '本地向量索引中未检索到「$query」的相关记录。'
        '建议改用 query_price_table 以设备名称关键词做精确统计。',
        summary: '语义检索 · 无命中',
        ok: false,
      );
    }
    final b = StringBuffer();
    for (final h in hits) {
      final label = ledger.add(
        kind: SourceKind.local,
        title: h.label,
        subtitle: '本地向量索引 · 相关度 ${h.score.toStringAsFixed(2)}',
        snippet: h.content,
      );
      b.writeln('[$label] ${h.label}（相关度 ${h.score.toStringAsFixed(2)}）');
      b.writeln(Fmt.clampText(h.content, 600));
      b.writeln('---');
    }
    b.writeln('以上为本地明细片段，金额单位万元。引用时请标注来源编号，如 [${ledger.items.first.label}]。');
    return ToolOutcome(b.toString(), summary: '语义检索 · 命中 ${hits.length} 条');
  }

  Future<ToolOutcome> _searchProfiles(Map<String, dynamic> args) async {
    final query = (args['query'] as String?)?.trim() ?? '';
    if (query.isEmpty) {
      return const ToolOutcome('检索语句为空。', summary: '检索语句为空', ok: false);
    }
    final topK = ((args['topK'] as num?)?.toInt() ??
            (settings.topK / 2).round())
        .clamp(1, 8)
        .toInt();
    final hits = await rag.searchProfiles(
      query,
      topK: topK,
      vectorWeight: settings.vectorWeight,
      bm25Weight: settings.bm25Weight,
    );
    if (hits.isEmpty) {
      return ToolOutcome(
        '未检索到「$query」的设备画像。',
        summary: '画像检索 · 无命中',
        ok: false,
      );
    }
    final b = StringBuffer();
    for (final h in hits) {
      final label = ledger.add(
        kind: SourceKind.local,
        title: h.label,
        subtitle: '设备画像 · 相关度 ${h.score.toStringAsFixed(2)}',
        snippet: h.content,
      );
      b.writeln('[$label] ${Fmt.clampText(h.content, 400)}');
    }
    return ToolOutcome(b.toString(), summary: '画像检索 · 命中 ${hits.length} 个品类');
  }

  Future<ToolOutcome> _webSearch(Map<String, dynamic> args) async {
    final query = (args['query'] as String?)?.trim() ?? '';
    if (query.isEmpty) {
      return const ToolOutcome('搜索词为空。', summary: '搜索词为空', ok: false);
    }
    if (!settings.webSearchEnabled) {
      return const ToolOutcome(
        '用户当前未开启联网搜索，无法访问外部网页。请仅基于本地数据回答，并说明这一限制。',
        summary: '联网搜索未开启',
        ok: false,
      );
    }
    if (settings.searchKey.trim().isEmpty) {
      return const ToolOutcome(
        '联网搜索缺少 API Key（可在设置中填写博查/Tavily/Serper 的密钥）。',
        summary: '联网搜索未配置密钥',
        ok: false,
      );
    }
    final count = ((args['count'] as num?)?.toInt() ?? 5).clamp(1, 8).toInt();
    final results = await search.search(
      query: query,
      provider: settings.searchProvider,
      apiKey: settings.searchKey,
      count: count,
    );
    if (results.isEmpty) {
      return ToolOutcome('联网搜索「$query」没有返回结果。', summary: '联网搜索 · 无结果', ok: false);
    }
    final b = StringBuffer();
    for (final r in results) {
      final label = ledger.add(
        kind: SourceKind.web,
        title: r.title,
        subtitle: r.site.isEmpty ? '网页' : r.site,
        snippet: r.snippet,
        url: r.url,
      );
      b.writeln('[$label] ${r.title}');
      b.writeln('URL: ${r.url}');
      b.writeln(Fmt.clampText(r.snippet, 300));
      b.writeln('---');
    }
    return ToolOutcome(b.toString(), summary: '联网搜索 · ${results.length} 条网页');
  }

  /// 给系统提示词用的数据概况。
  static String overviewText({
    required int total,
    required int devices,
    required int brands,
    required int? yearMin,
    required int? yearMax,
    required double? medianWan,
  }) {
    if (total == 0) return '本地数据库当前为空（尚未导入数据）。';
    final years = (yearMin != null && yearMax != null) ? '$yearMin–$yearMax' : '未知';
    return '本地数据集：$total 条中标记录，覆盖 $devices 种设备、$brands 个品牌，'
        '年份 $years，成交金额中位数 ${Fmt.num2(medianWan)} 万元。'
        '字段：设备名称、品牌、型号、采购单位、中标单位、中标日期、中标金额。';
  }

  static String debugJson(Object? o) {
    const enc = JsonEncoder.withIndent('  ');
    return enc.convert(o);
  }
}
