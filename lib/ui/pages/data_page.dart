import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../ai/chat_controller.dart';
import '../../data/import_service.dart';
import '../../data/rag_index_service.dart';
import '../../data/record_repository.dart';
import '../theme.dart';

class DataPage extends StatefulWidget {
  const DataPage({super.key});

  @override
  State<DataPage> createState() => _DataPageState();
}

class _DataPageState extends State<DataPage> {
  DatasetStats? _stats;
  RagStats? _rag;
  bool _precomputed = false;
  bool _loading = true;
  bool _importing = false;
  ImportProgress? _progress;
  ImportPreset _preset = ImportPreset.quick;
  ImportOutcome? _last;

  final _testCtrl = TextEditingController();
  List<RagHit> _testHits = const [];
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    _testCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final repo = context.read<RecordRepository>();
    final rag = context.read<RagIndexService>();
    setState(() => _loading = true);
    final s = await repo.stats();
    final r = await rag.stats();
    // 恢复上次导入用的范围：导入完成时会写入 import_preset 元数据，
    // 否则每次进页面都回落「快速体验」，与实际索引规模不符。
    final savedPreset = await repo.getMeta('import_preset');
    if (!mounted) return;
    setState(() {
      _stats = s;
      _rag = r;
      _precomputed = rag.precomputedAvailable;
      _preset = ImportPreset.values.firstWhere(
        (e) => e.name == savedPreset,
        orElse: () => ImportPreset.quick,
      );
      _loading = false;
    });
  }

  Future<void> _runImport({
    required bool rebuildOnly,
    Uint8List? bytes,
    String? sourceName,
  }) async {
    if (_importing) return;
    final importer = context.read<ImportService>();
    setState(() {
      _importing = true;
      _progress = null;
      _last = null;
    });
    try {
      final outcome = await importer.run(
        preset: _preset,
        csvBytes: bytes,
        sourceName: sourceName ?? '医疗设备采购成交中标价格.csv',
        reimportStructured: !rebuildOnly,
        onProgress: (p) {
          if (!mounted) return;
          setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      setState(() => _last = outcome);
      final hits = context.read<RagIndexService>().precomputedHits;
      final misses = context.read<RagIndexService>().precomputedMisses;
      _toast(outcome.cancelled
          ? '已取消，已完成部分已保留'
          : '完成：${outcome.rows} 条记录，'
              '${outcome.profileDocs + outcome.recordDocs} 个向量片段，'
              '用时 ${Fmt.duration(outcome.elapsed)}'
              '${misses + hits > 0 ? '｜预置向量命中 $hits / ${hits + misses}' : ''}');
    } catch (e) {
      if (!mounted) return;
      _toast('导入失败：$e');
    } finally {
      if (mounted) {
        setState(() => _importing = false);
        await _refresh();
        if (mounted) await context.read<ChatController>().refreshDataset();
      }
    }
  }

  Future<void> _pickCsv() async {
    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv', 'txt'],
        withData: false,
      );
      if (res == null || res.files.isEmpty) return;
      final path = res.files.single.path;
      if (path == null) {
        _toast('无法读取该文件路径，请把文件复制到本地存储后重试');
        return;
      }
      final bytes = await ImportService.readFileBytes(path);
      if (!mounted) return;
      await _runImport(
        rebuildOnly: false,
        bytes: bytes,
        sourceName: res.files.single.name,
      );
    } catch (e) {
      _toast('选择文件失败：$e');
    }
  }

  Future<void> _clearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空本地数据？'),
        content: const Text('将删除结构化表与全部向量索引，需要重新导入才能问答。此操作不可撤销。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFB3261E)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认清空'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _importing = true);
    try {
      final repo = context.read<RecordRepository>();
      final rag = context.read<RagIndexService>();
      await repo.clear();
      await rag.clear();
      _toast('已清空');
    } catch (e) {
      _toast('清空失败：$e');
    } finally {
      if (mounted) {
        setState(() => _importing = false);
        await _refresh();
        if (mounted) await context.read<ChatController>().refreshDataset();
      }
    }
  }

  Future<void> _runTest() async {
    final q = _testCtrl.text.trim();
    if (q.isEmpty) return;
    final rag = context.read<RagIndexService>();
    setState(() => _testing = true);
    try {
      final hits = await rag.searchRecords(q, topK: 6);
      if (!mounted) return;
      setState(() => _testHits = hits);
    } catch (e) {
      _toast('检索失败：$e');
    } finally {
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
    final stats = _stats ?? DatasetStats.empty;
    final rag = _rag ?? const RagStats(chunks: 0, sources: 0);

    return Scaffold(
      appBar: AppBar(
        title: const Text('数据与索引'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh, size: 21),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: _loading && _stats == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
              children: [
                _OverviewCard(stats: stats),
                const SizedBox(height: 12),
                _IndexCard(
                  rag: rag,
                  hasData: stats.total > 0,
                  precomputed: _precomputed,
                ),
                const SizedBox(height: 12),
                _ImportCard(
                  preset: _preset,
                  importing: _importing,
                  progress: _progress,
                  last: _last,
                  hasData: stats.total > 0,
                  onPreset: (p) => setState(() => _preset = p),
                  onImportAll: () => _runImport(rebuildOnly: false),
                  onRebuildIndex: () => _runImport(rebuildOnly: true),
                  onPickCsv: _pickCsv,
                  onCancel: () => context.read<ImportService>().cancel(),
                  onClear: _clearAll,
                ),
                const SizedBox(height: 12),
                _TestCard(
                  controller: _testCtrl,
                  hits: _testHits,
                  testing: _testing,
                  onRun: _runTest,
                ),
                const SizedBox(height: 12),
                const _AboutDataCard(),
              ],
            ),
    );
  }
}

class _OverviewCard extends StatelessWidget {
  const _OverviewCard({required this.stats});

  final DatasetStats stats;

  @override
  Widget build(BuildContext context) {
    final years = (stats.yearMin != null && stats.yearMax != null)
        ? '${stats.yearMin}–${stats.yearMax}'
        : '—';
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('数据集概览',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 14),
          Row(
            children: [
              _Metric(label: '中标记录', value: Fmt.int0(stats.total)),
              _Metric(label: '设备品类', value: Fmt.int0(stats.devices)),
              _Metric(label: '品牌', value: Fmt.int0(stats.brands)),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _Metric(label: '采购单位', value: Fmt.int0(stats.buyers)),
              _Metric(label: '年份跨度', value: years),
              _Metric(label: '金额中位数', value: Fmt.num2(stats.medianWan)),
            ],
          ),
          if (stats.total == 0) ...[
            const SizedBox(height: 12),
            const Text(
              '本地还没有数据，请在下方执行一次导入。',
              style: TextStyle(fontSize: 12, color: Color(0xFF9A5B00)),
            ),
          ],
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(
                fontSize: 19, fontWeight: FontWeight.w700, height: 1.2),
          ),
          const SizedBox(height: 3),
          Text(label,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B7C84))),
        ],
      ),
    );
  }
}

class _IndexCard extends StatelessWidget {
  const _IndexCard({
    required this.rag,
    required this.hasData,
    required this.precomputed,
  });

  final RagStats rag;
  final bool hasData;
  final bool precomputed;

  @override
  Widget build(BuildContext context) {
    final ready = rag.chunks > 0;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('本地向量索引',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: ready
                      ? const Color(0xFFE7F4F1)
                      : const Color(0xFFF2F5F7),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  ready ? '可用' : '未构建',
                  style: TextStyle(
                    fontSize: 11,
                    color: ready
                        ? const Color(0xFF0B6B58)
                        : const Color(0xFF6B7C84),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _Metric(label: '向量片段', value: Fmt.int0(rag.chunks)),
              _Metric(label: '文档来源', value: Fmt.int0(rag.sources)),
              const _Metric(label: '嵌入模型', value: 'BGE-zh'),
            ],
          ),
          if (rag.chunks > 0) ...[
            const SizedBox(height: 6),
            Text(
              '明细批次 ${Fmt.int0(rag.recordChunks)} 片 · 设备画像 ${Fmt.int0(rag.profileChunks)} 片',
              style: const TextStyle(fontSize: 11, color: Color(0xFF8B9AA2)),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(
                precomputed ? Icons.bolt : Icons.info_outline,
                size: 14,
                color: precomputed
                    ? const Color(0xFF0B6B58)
                    : const Color(0xFF8B9AA2),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  precomputed
                      ? '已随包内置预计算向量：导入时直接查表，跳过大部分 ONNX 推理。'
                      : '未找到预置向量文件，导入时将逐个文本现场推理（较慢）。',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.5,
                    color: precomputed
                        ? const Color(0xFF0B6B58)
                        : const Color(0xFF8B9AA2),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            hasData && !ready
                ? '结构化数据已就绪，但向量索引为空：语义检索不可用，请在下方重建索引。'
                : '模型：bge-small-zh-v1.5（INT8，512 维，24MB），全部在手机本地运行，'
                    '检索过程不联网、不上传数据。',
            style: const TextStyle(
                fontSize: 11.5, height: 1.55, color: Color(0xFF6B7C84)),
          ),
        ],
      ),
    );
  }
}

class _ImportCard extends StatelessWidget {
  const _ImportCard({
    required this.preset,
    required this.importing,
    required this.progress,
    required this.last,
    required this.hasData,
    required this.onPreset,
    required this.onImportAll,
    required this.onRebuildIndex,
    required this.onPickCsv,
    required this.onCancel,
    required this.onClear,
  });

  final ImportPreset preset;
  final bool importing;
  final ImportProgress? progress;
  final ImportOutcome? last;
  final bool hasData;
  final ValueChanged<ImportPreset> onPreset;
  final VoidCallback onImportAll;
  final VoidCallback onRebuildIndex;
  final VoidCallback onPickCsv;
  final VoidCallback onCancel;
  final VoidCallback onClear;

  String _phaseLabel(ImportPhase p) => switch (p) {
        ImportPhase.preparing => '准备',
        ImportPhase.parsing => '写入结构化表',
        ImportPhase.profiles => '生成设备画像',
        ImportPhase.records => '向量化明细',
        ImportPhase.finalizing => '提交索引',
        ImportPhase.done => '完成',
      };

  @override
  Widget build(BuildContext context) {
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('导入与索引',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          const Text(
            '内置数据集已随 App 打包（CSV，GBK 原表转 UTF-8，18.4 万行）。'
            '导入时会先写入结构化表，再在本地生成向量。',
            style: TextStyle(fontSize: 11.5, height: 1.55, color: Color(0xFF6B7C84)),
          ),
          const SizedBox(height: 12),
          ...ImportPreset.values.map((p) => InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: importing ? null : () => onPreset(p),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        preset == p
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        size: 18,
                        color: preset == p
                            ? const Color(0xFF0E7490)
                            : const Color(0xFF9AA8AF),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.label,
                                style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600)),
                            const SizedBox(height: 2),
                            Text(p.desc,
                                style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFF6B7C84))),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              )),
          const SizedBox(height: 10),
          if (importing) ...[
            LinearProgressIndicator(
              value: progress?.fraction,
              minHeight: 5,
              borderRadius: BorderRadius.circular(3),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    progress == null
                        ? '正在启动…'
                        : '${_phaseLabel(progress!.phase)} · ${progress!.message}',
                    style: const TextStyle(
                        fontSize: 11.5, color: Color(0xFF5B6B73)),
                  ),
                ),
                TextButton(
                  onPressed: onCancel,
                  child: const Text('取消', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ] else ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: onImportAll,
                icon: const Icon(Icons.playlist_add_check, size: 18),
                label: const Text('开始导入并建立索引'),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: hasData ? onRebuildIndex : null,
                    child: const Text('仅重建向量索引',
                        style: TextStyle(fontSize: 12.5)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: onPickCsv,
                    child: const Text('导入其他 CSV',
                        style: TextStyle(fontSize: 12.5)),
                  ),
                ),
              ],
            ),
          ],
          if (last != null && !importing) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF5F7F9),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '上次导入：${last!.rows} 条记录｜画像 ${last!.profileDocs} 个｜'
                '明细批次 ${last!.recordDocs} 个｜用时 ${Fmt.duration(last!.elapsed)}'
                '${last!.cancelled ? '（已取消）' : ''}',
                style: const TextStyle(fontSize: 11.5, color: Color(0xFF5B6B73)),
              ),
            ),
          ],
          const SizedBox(height: 12),
          const Divider(),
          const SizedBox(height: 8),
          Row(
            children: [
              const Expanded(
                child: Text('危险操作：删除全部本地数据与索引',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF8B5A55))),
              ),
              TextButton(
                onPressed: importing ? null : onClear,
                child: const Text('清空',
                    style: TextStyle(
                        fontSize: 12, color: Color(0xFFB3261E))),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TestCard extends StatelessWidget {
  const _TestCard({
    required this.controller,
    required this.hits,
    required this.testing,
    required this.onRun,
  });

  final TextEditingController controller;
  final List<RagHit> hits;
  final bool testing;
  final VoidCallback onRun;

  @override
  Widget build(BuildContext context) {
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('检索测试',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          const Text('验证本地向量检索效果（只查明细批次，不调用大模型）。',
              style: TextStyle(fontSize: 11.5, color: Color(0xFF6B7C84))),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  onSubmitted: (_) => onRun(),
                  decoration: const InputDecoration(
                    hintText: '例如：县级医院口腔 CT',
                    hintStyle: TextStyle(fontSize: 13),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: testing ? null : onRun,
                child: testing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('检索'),
              ),
            ],
          ),
          if (hits.isNotEmpty) ...[
            const SizedBox(height: 10),
            ...hits.map((h) => Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF7F9FA),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            h.label,
                            style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF0B6B58)),
                          ),
                          const Spacer(),
                          Text(
                            h.score.toStringAsFixed(3),
                            style: const TextStyle(
                                fontSize: 10.5, color: Color(0xFF9AA8AF)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        h.content,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, height: 1.5),
                      ),
                    ],
                  ),
                )),
          ],
        ],
      ),
    );
  }
}

class _AboutDataCard extends StatelessWidget {
  const _AboutDataCard();

  @override
  Widget build(BuildContext context) {
    return const PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('数据说明',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          SizedBox(height: 8),
          Text(
            '来源：《医疗设备采购成交中标价格》，字段含设备名称、品牌、型号、采购单位、'
            '中标单位、中标日期、中标金额（元/万元）。原表为 GBK 编码，已转换为 UTF-8 并随包分发。\n\n'
            '已知数据特征：约 1.8% 记录缺少金额；少量日期异常（如 1900-01-00）会被丢弃；'
            '品牌字段中的「略」按空值处理；个别金额存在单位异常，建议用中位数而非均值判断行情。',
            style: TextStyle(fontSize: 11.5, height: 1.65, color: Color(0xFF5B6B73)),
          ),
        ],
      ),
    );
  }
}
