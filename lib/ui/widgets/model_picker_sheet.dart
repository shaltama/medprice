import 'package:flutter/material.dart';

import '../../ai/llm_client.dart';
import '../../data/settings_store.dart';

/// 模型选择面板：支持「预设候选」「从服务端拉取完整列表」「手动输入」三种方式。
///
/// 返回选中的模型 id；取消返回 null。
Future<String?> showModelPickerSheet(
  BuildContext context, {
  required String baseUrl,
  required String apiKey,
  required String current,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ModelPickerSheet(
      baseUrl: baseUrl,
      apiKey: apiKey,
      current: current,
    ),
  );
}

class _ModelPickerSheet extends StatefulWidget {
  const _ModelPickerSheet({
    required this.baseUrl,
    required this.apiKey,
    required this.current,
  });

  final String baseUrl;
  final String apiKey;
  final String current;

  @override
  State<_ModelPickerSheet> createState() => _ModelPickerSheetState();
}

class _ModelPickerSheetState extends State<_ModelPickerSheet> {
  late final TextEditingController _filter;
  late final TextEditingController _manual;
  List<String> _remote = const [];
  bool _loading = false;
  String? _error;
  bool _loadedOnce = false;

  @override
  void initState() {
    super.initState();
    _filter = TextEditingController();
    _manual = TextEditingController(text: widget.current);
  }

  @override
  void dispose() {
    _filter.dispose();
    _manual.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final client = LlmClient();
    try {
      final models = await client.listModels(
        baseUrl: widget.baseUrl,
        apiKey: widget.apiKey,
      );
      if (!mounted) return;
      setState(() {
        _remote = models;
        _loadedOnce = true;
        _loading = false;
        if (models.isEmpty) _error = '服务端返回了空列表';
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadedOnce = true;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadedOnce = true;
        _error = '$e';
      });
    } finally {
      client.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final hints = AppSettings.hintsForBaseUrl(widget.baseUrl);
    final source = _remote.isNotEmpty ? _remote : hints;
    final q = _filter.text.trim().toLowerCase();
    final shown = q.isEmpty
        ? source
        : source.where((m) => m.toLowerCase().contains(q)).toList();

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 12,
      ),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.72,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Text('选择模型',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                widget.baseUrl.isEmpty ? '未填写 Base URL' : widget.baseUrl,
                style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B7C84)),
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _filter,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: '筛选模型名…',
                        hintStyle: TextStyle(fontSize: 13),
                        prefixIcon: Icon(Icons.search, size: 18),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: _loading ? null : _fetch,
                    child: _loading
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(_loadedOnce ? '刷新' : '拉取列表'),
                  ),
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  _error!,
                  style: const TextStyle(fontSize: 11.5, color: Color(0xFFB3261E)),
                ),
              ),
            if (!_loadedOnce && !_loading)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  '点「拉取列表」会请求 GET {Base URL}/models，获取该服务商账号下可用模型。'
                  '下面先列出常见候选。',
                  style: TextStyle(fontSize: 11.5, height: 1.5, color: Color(0xFF8B9AA2)),
                ),
              ),
            const SizedBox(height: 6),
            Expanded(
              child: shown.isEmpty
                  ? const Center(
                      child: Text('没有匹配的模型',
                          style: TextStyle(fontSize: 12, color: Color(0xFF8B9AA2))),
                    )
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (_, i) {
                        final m = shown[i];
                        return ListTile(
                          dense: true,
                          title: Text(m, style: const TextStyle(fontSize: 13.5)),
                          trailing: m == widget.current
                              ? const Icon(Icons.check,
                                  size: 18, color: Color(0xFF0E7490))
                              : null,
                          onTap: () => Navigator.pop(context, m),
                        );
                      },
                    ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _manual,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: '手动输入模型 id',
                        labelStyle: TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () {
                      final v = _manual.text.trim();
                      if (v.isNotEmpty) Navigator.pop(context, v);
                    },
                    child: const Text('使用'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
