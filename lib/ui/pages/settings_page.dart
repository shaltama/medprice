import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ai/chat_controller.dart';
import '../../ai/llm_client.dart';
import '../../data/settings_store.dart';
import '../theme.dart';
import '../widgets/model_picker_sheet.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late TextEditingController _apiKey;
  late TextEditingController _baseUrl;
  late TextEditingController _searchKey;
  late String _model;
  late double _temperature;
  late bool _webEnabled;
  late SearchProvider _provider;
  late int _topK;
  late int _tokenBudget;
  late double _vectorWeight;
  late int _rounds;

  bool _obscure = true;
  bool _saving = false;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    final s = context.read<SettingsStore>().value;
    _apiKey = TextEditingController(text: s.apiKey);
    _baseUrl = TextEditingController(text: s.baseUrl);
    _searchKey = TextEditingController(text: s.searchKey);
    _model = s.model;
    _temperature = s.temperature;
    _webEnabled = s.webSearchEnabled;
    _provider = s.searchProvider;
    _topK = s.topK;
    _tokenBudget = s.tokenBudget;
    _vectorWeight = s.vectorWeight;
    _rounds = s.maxToolRounds;
  }

  @override
  void dispose() {
    _apiKey.dispose();
    _baseUrl.dispose();
    _searchKey.dispose();
    super.dispose();
  }

  AppSettings _collect() => AppSettings(
        apiKey: _apiKey.text.trim(),
        baseUrl: _baseUrl.text.trim().isEmpty
            ? context.read<SettingsStore>().value.baseUrl
            : _baseUrl.text.trim(),
        model: _model,
        temperature: _temperature,
        webSearchEnabled: _webEnabled,
        searchProvider: _provider,
        searchKey: _searchKey.text.trim(),
        topK: _topK,
        tokenBudget: _tokenBudget,
        vectorWeight: _vectorWeight,
        bm25Weight: 1 - _vectorWeight,
        maxToolRounds: _rounds,
      );

  Future<void> _save() async {
    setState(() => _saving = true);
    final next = _collect();
    await context.read<SettingsStore>().update(next);
    if (!mounted) return;
    // 设置页的联网开关作为对话页开关的默认值同步过去
    context.read<ChatController>().toggleWeb(next.webSearchEnabled);
    setState(() => _saving = false);
    _toast('设置已保存');
  }

  Future<void> _test() async {
    final s = _collect();
    if (s.apiKey.isEmpty) {
      _toast('请先填写 API Key');
      return;
    }
    setState(() => _testing = true);
    final client = LlmClient();
    try {
      final res = await client.chat(
        baseUrl: s.baseUrl,
        apiKey: s.apiKey,
        model: s.model,
        messages: [
          {'role': 'user', 'content': '只回复两个字：正常'}
        ],
        stream: false,
        maxTokens: 24,
        temperature: 0,
      );
      if (!mounted) return;
      _toast('连接成功（${s.model.split('/').last}）：${res.content.trim()}');
    } on ApiException catch (e) {
      if (!mounted) return;
      _toast(e.message);
    } catch (e) {
      if (!mounted) return;
      _toast('连接失败：$e');
    } finally {
      client.close();
      if (mounted) setState(() => _testing = false);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 4)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsStore>().value;

    return Scaffold(
      appBar: AppBar(
        title: const Text('设置'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: const Text('保存'),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          _SectionTitle('大模型接口（OpenAI 兼容）'),
          PanelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _FieldLabel('服务商预设'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: ApiPreset.values
                      .map((p) => ChoiceChip(
                            label: Text(p.label,
                                style: const TextStyle(fontSize: 12)),
                            selected:
                                ApiPreset.fromBaseUrl(_baseUrl.text) == p,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) {
                              setState(() {
                                if (p != ApiPreset.custom) {
                                  _baseUrl.text = p.baseUrl;
                                }
                                if (p.models.isNotEmpty &&
                                    !p.models.contains(_model)) {
                                  _model = p.models.first;
                                }
                              });
                            },
                          ))
                      .toList(),
                ),
                const SizedBox(height: 12),
                const _FieldLabel('API Key'),
                TextField(
                  controller: _apiKey,
                  obscureText: _obscure,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    hintText: ApiPreset.fromBaseUrl(_baseUrl.text).keyHint,
                    hintStyle: const TextStyle(fontSize: 13),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscure ? Icons.visibility_off : Icons.visibility,
                        size: 18,
                      ),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const _FieldLabel('模型'),
                _PickerTile(
                  value: _model,
                  title: AppSettings.modelOptions[_model] ?? _model,
                  subtitle: _model,
                  onTap: () => _pickModel(),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '可从服务端拉取该账号可用模型列表（GET {Base URL}/models）',
                        style: TextStyle(fontSize: 11, color: Color(0xFF8B9AA2)),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _fetchModels,
                      icon: const Icon(Icons.cloud_download_outlined, size: 15),
                      label: const Text('拉取模型列表',
                          style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const _FieldLabel('Base URL'),
                TextField(
                  controller: _baseUrl,
                  autocorrect: false,
                  keyboardType: TextInputType.url,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: 'https://api.siliconflow.cn/v1',
                    hintStyle: TextStyle(fontSize: 13),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Expanded(child: _FieldLabel('温度（越低越稳定）')),
                    Text(_temperature.toStringAsFixed(2),
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFF5B6B73))),
                  ],
                ),
                Slider(
                  value: _temperature,
                  min: 0,
                  max: 1,
                  divisions: 20,
                  onChanged: (v) => setState(() => _temperature = v),
                ),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _testing ? null : _test,
                        icon: _testing
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.wifi_tethering, size: 17),
                        label: Text(_testing ? '测试中…' : '测试连接'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: _saving ? null : _save,
                        child: const Text('保存设置'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'API Key 仅保存在本机（SharedPreferences），除你配置的模型服务外不会发往任何第三方。',
                  style: TextStyle(fontSize: 11, color: Color(0xFF8B9AA2)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _SectionTitle('联网搜索'),
          PanelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('允许模型联网补充资料',
                          style: TextStyle(
                              fontSize: 13.5, fontWeight: FontWeight.w600)),
                    ),
                    Switch(
                      value: _webEnabled,
                      onChanged: (v) => setState(() => _webEnabled = v),
                    ),
                  ],
                ),
                const Text(
                  '开启后，模型可在本地数据不足时搜索厂商背景、产品参数、政策与市场行情；'
                  '本地检索本身仍然完全离线。',
                  style: TextStyle(
                      fontSize: 11.5, height: 1.55, color: Color(0xFF6B7C84)),
                ),
                const SizedBox(height: 14),
                const _FieldLabel('搜索服务'),
                _PickerTile(
                  value: _provider.short,
                  title: _provider.label,
                  subtitle: '每次搜索按条计费，通常 < 0.01 元',
                  onTap: _pickProvider,
                ),
                const SizedBox(height: 14),
                const _FieldLabel('搜索 API Key'),
                TextField(
                  controller: _searchKey,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    hintText: _provider.keyHint,
                    hintStyle: const TextStyle(fontSize: 13),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _open(
                      _provider == SearchProvider.bocha
                          ? 'https://open.bocha.cn'
                          : _provider == SearchProvider.tavily
                              ? 'https://tavily.com'
                              : 'https://serper.dev',
                    ),
                    icon: const Icon(Icons.open_in_new, size: 14),
                    label: const Text('前往申请 Key',
                        style: TextStyle(fontSize: 12)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _SectionTitle('检索与生成'),
          PanelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(child: _FieldLabel('召回条数 topK')),
                    Text('$_topK',
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFF5B6B73))),
                  ],
                ),
                Slider(
                  value: _topK.toDouble(),
                  min: 4,
                  max: 12,
                  divisions: 8,
                  onChanged: (v) => setState(() => _topK = v.round()),
                ),
                Row(
                  children: [
                    const Expanded(child: _FieldLabel('回答长度上限 max_tokens')),
                    Text('$_tokenBudget',
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFF5B6B73))),
                  ],
                ),
                Slider(
                  value: _tokenBudget.toDouble(),
                  min: 1200,
                  max: 4000,
                  divisions: 28,
                  onChanged: (v) =>
                      setState(() => _tokenBudget = (v / 100).round() * 100),
                ),
                Row(
                  children: [
                    const Expanded(child: _FieldLabel('向量 / 关键词权重')),
                    Text(
                      '${_vectorWeight.toStringAsFixed(1)} / '
                      '${(1 - _vectorWeight).toStringAsFixed(1)}',
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF5B6B73)),
                    ),
                  ],
                ),
                Slider(
                  value: _vectorWeight,
                  min: 0.1,
                  max: 0.9,
                  divisions: 8,
                  onChanged: (v) => setState(() => _vectorWeight = v),
                ),
                const Text(
                  '中文长句、口语化提问建议向量权重高一些（0.6~0.7）；'
                  '精确型号、品牌名建议降低到 0.4~0.5，让 BM25 关键词起作用。',
                  style: TextStyle(fontSize: 11, height: 1.5, color: Color(0xFF8B9AA2)),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Expanded(child: _FieldLabel('最大工具轮次')),
                    Text('$_rounds',
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFF5B6B73))),
                  ],
                ),
                Slider(
                  value: _rounds.toDouble(),
                  min: 2,
                  max: 6,
                  divisions: 4,
                  onChanged: (v) => setState(() => _rounds = v.round()),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _SectionTitle('关于'),
          PanelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _AboutRow(label: '应用', value: '医械智研 1.0.0'),
                const _AboutRow(label: '本地引擎', value: 'mobile_rag_engine 0.24.0（本地补丁）'),
                const _AboutRow(label: '向量来源', value: '构建期预置 + 本地 ONNX 兜底'),
                const _AboutRow(label: '嵌入模型', value: 'bge-small-zh-v1.5 INT8 · 512 维'),
                _AboutRow(label: '大模型', value: settings.model),
                const SizedBox(height: 8),
                const Text(
                  '所有中标数据与向量索引都保存在手机本地；只有问答请求（含检索到的片段）'
                  '会发送到你配置的模型服务（如硅基流动 / DeepSeek / OpenAI / 本地 Ollama）。',
                  style: TextStyle(
                      fontSize: 11.5, height: 1.6, color: Color(0xFF6B7C84)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickModel() async {
    final picked = await showModelPickerSheet(
      context,
      baseUrl: _baseUrl.text.trim(),
      apiKey: _apiKey.text.trim(),
      current: _model,
    );
    if (picked != null && mounted) setState(() => _model = picked);
  }

  Future<void> _fetchModels() => _pickModel();

  Future<void> _pickProvider() async {
    final picked = await _showPicker(
      title: '选择搜索服务',
      items: SearchProvider.values
          .map((e) => _PickerItem(value: e.name, title: e.label, subtitle: ''))
          .toList(),
      current: _provider.name,
    );
    if (picked != null) {
      setState(() => _provider = SearchProviderX.parse(picked));
    }
  }

  Future<String?> _showPicker({
    required String title,
    required List<_PickerItem> items,
    required String current,
  }) {
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(title,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600)),
              ),
            ),
            ...items.map((it) => ListTile(
                  title: Text(it.title, style: const TextStyle(fontSize: 14)),
                  subtitle: it.subtitle.isEmpty
                      ? null
                      : Text(it.subtitle,
                          style: const TextStyle(fontSize: 11.5)),
                  trailing: it.value == current
                      ? const Icon(Icons.check, size: 18, color: Color(0xFF0E7490))
                      : null,
                  onTap: () => Navigator.pop(ctx, it.value),
                )),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}

class _PickerItem {
  final String value;
  final String title;
  final String subtitle;
  const _PickerItem({
    required this.value,
    required this.title,
    required this.subtitle,
  });
}

class _PickerTile extends StatelessWidget {
  const _PickerTile({
    required this.value,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String value;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFDCE4E9)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 13.5)),
                  if (subtitle.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(subtitle,
                          style: const TextStyle(
                              fontSize: 10.5, color: Color(0xFF8B9AA2))),
                    ),
                ],
              ),
            ),
            const Icon(Icons.unfold_more, size: 16, color: Color(0xFF8B9AA2)),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: Color(0xFF6B7C84),
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: const TextStyle(fontSize: 12, color: Color(0xFF5B6B73)),
      ),
    );
  }
}

class _AboutRow extends StatelessWidget {
  const _AboutRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 76,
            child: Text(label,
                style: const TextStyle(fontSize: 12, color: Color(0xFF8B9AA2))),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(fontSize: 12.5, color: Color(0xFF1B2B33))),
          ),
        ],
      ),
    );
  }
}
