import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

import 'csv_parser.dart';
import 'rag_doc_text.dart';
import 'models/device_record.dart';
import 'rag_index_service.dart';
import 'record_repository.dart';

/// 索引规模预设。
enum ImportPreset {
  quick(
    label: '快速体验',
    desc: '设备画像 800 个 + 最近 1.2 万条明细，约 3~6 分钟',
    detailLimit: 12000,
    profileLimit: 800,
  ),
  standard(
    label: '标准',
    desc: '设备画像 3000 个 + 6 万条明细，约 15~25 分钟',
    detailLimit: 60000,
    profileLimit: 3000,
  ),
  full(
    label: '全量',
    desc: '全部 18.4 万条明细 + 设备画像，约 40~90 分钟',
    detailLimit: null,
    profileLimit: 50000,
  );

  const ImportPreset({
    required this.label,
    required this.desc,
    required this.detailLimit,
    required this.profileLimit,
  });

  final String label;
  final String desc;
  final int? detailLimit;
  final int profileLimit;
}

enum ImportPhase { preparing, parsing, profiles, records, finalizing, done }

class ImportProgress {
  final ImportPhase phase;
  final int done;
  final int total;
  final String message;

  const ImportProgress({
    required this.phase,
    required this.done,
    required this.total,
    required this.message,
  });

  double get fraction => total <= 0 ? 0 : (done / total).clamp(0.0, 1.0);
}

class ImportOutcome {
  final int rows;
  final int profileDocs;
  final int recordDocs;
  final Duration elapsed;
  final bool cancelled;

  const ImportOutcome({
    required this.rows,
    required this.profileDocs,
    required this.recordDocs,
    required this.elapsed,
    required this.cancelled,
  });
}

class ImportCancelled implements Exception {
  const ImportCancelled();
  @override
  String toString() => '导入已取消';
}

class ImportService {
  ImportService({required this.repo, required this.rag});

  final RecordRepository repo;
  final RagIndexService rag;

  static const bundledAsset = 'assets/data/medical_devices.csv.gz';
  static const rowsPerDoc = 8;

  bool _cancelled = false;

  void cancel() => _cancelled = true;

  void resetCancel() => _cancelled = false;

  void _check() {
    if (_cancelled) throw const ImportCancelled();
  }

  Future<ImportOutcome> run({
    required ImportPreset preset,
    Uint8List? csvBytes,
    String sourceName = '医疗设备采购成交中标价格.csv',
    bool reimportStructured = false,
    void Function(ImportProgress)? onProgress,
  }) async {
    resetCancel();
    final sw = Stopwatch()..start();
    var rows = 0;
    var profileDocs = 0;
    var recordDocs = 0;

    void report(ImportPhase phase, int done, int total, String msg) {
      onProgress?.call(ImportProgress(
        phase: phase,
        done: done,
        total: total,
        message: msg,
      ));
    }

    try {
      report(ImportPhase.preparing, 0, 1, '检查本地数据…');
      final existing = await repo.count();
      final needImport = reimportStructured || csvBytes != null || existing == 0;

      if (needImport) {
        final bytes = csvBytes ?? await _loadBundled();
        _check();
        report(ImportPhase.parsing, 0, 1, '解码 CSV（自动识别 UTF-8 / GBK）…');
        final text = CsvParser.decodeBytes(bytes);
        final totalLines = CsvParser.countRows(text);

        await repo.clear();
        report(ImportPhase.parsing, 0, totalLines, '解析并写入结构化表…');

        CsvColumns? cols;
        var headerPending = true;
        var inserted = 0;
        var lastTick = DateTime.now();

        await CsvParser.forEachRowBatched(text, (batch) async {
          _check();
          final recs = <DeviceRecord>[];
          for (final row in batch) {
            if (headerPending) {
              headerPending = false;
              cols = CsvColumns.fromHeader(row);
              if (cols == null) {
                throw const FormatException('未找到「设备名称」列，请确认 CSV 表头。');
              }
              continue;
            }
            final c = cols;
            if (c == null) continue;
            final rec = DeviceRecord.fromRow(row, c);
            if (rec.device.isEmpty) continue;
            recs.add(rec);
          }
          if (recs.isEmpty) return;
          await repo.insertBatch(recs);
          inserted += recs.length;
          final now = DateTime.now();
          if (now.difference(lastTick).inMilliseconds > 150) {
            lastTick = now;
            report(ImportPhase.parsing, inserted, totalLines,
                '已写入 $inserted 条记录');
          }
        });

        rows = inserted;
        report(ImportPhase.parsing, rows, rows, '结构化表就绪：$rows 条');
      } else {
        rows = existing;
        report(ImportPhase.parsing, existing, existing, '复用已有结构化数据：$existing 条');
      }

      _check();
      report(ImportPhase.profiles, 0, 1, '清空旧向量索引…');
      await rag.clear();

      // ---- 设备画像 ----
      final seeds = await repo.deviceSeeds(
        minSamples: 3,
        limit: preset.profileLimit,
      );
      final dist = await repo.brandDistribution(
        only: seeds.map((e) => e.device).toSet(),
      );

      final detailRows = preset.detailLimit ?? rows;
      final batchCount = (detailRows + rowsPerDoc - 1) ~/ rowsPerDoc;
      final totalDocs = seeds.length + batchCount;
      var doneDocs = 0;

      report(ImportPhase.profiles, 0, totalDocs, '生成设备画像文档…');
      for (final s in seeds) {
        _check();
        await rag.addProfile(
          profileDocText(s, dist[s.device] ?? const []),
          {'type': 'profile', 'device': s.device, 'count': s.count},
        );
        profileDocs++;
        doneDocs++;
        if (profileDocs % 20 == 0) {
          report(ImportPhase.profiles, doneDocs, totalDocs,
              '设备画像 $profileDocs/${seeds.length}');
        }
      }

      // ---- 明细批次 ----
      report(ImportPhase.records, doneDocs, totalDocs, '向量化中标明细…');
      var offset = 0;
      var batchNo = 0;
      var lastRecordTick = DateTime.now();
      while (offset < detailRows) {
        _check();
        final take = (detailRows - offset) > 200 ? 200 : detailRows - offset;
        final page = await repo.page(offset: offset, limit: take);
        if (page.isEmpty) break;
        for (var i = 0; i < page.length; i += rowsPerDoc) {
          _check();
          final end = (i + rowsPerDoc) > page.length ? page.length : i + rowsPerDoc;
          final slice = page.sublist(i, end);
          if (slice.isEmpty) continue;
          batchNo++;
          await rag.addRecordBatch(batchDocText(batchNo, slice), {
            'type': 'batch',
            'batch': batchNo,
            'count': slice.length,
          });
          recordDocs++;
          doneDocs++;
        }
        offset += page.length;
        final now = DateTime.now();
        if (now.difference(lastRecordTick).inMilliseconds > 200) {
          lastRecordTick = now;
          report(ImportPhase.records, doneDocs, totalDocs,
              '已向量化 $recordDocs 个批次（$offset/$detailRows 条）');
        }
      }

      report(ImportPhase.finalizing, doneDocs, totalDocs, '提交索引…');
      await rag.flush();
      await repo.setMeta('imported_at', DateTime.now().toIso8601String());
      await repo.setMeta('import_rows', '$rows');
      await repo.setMeta('import_source', sourceName);
      await repo.setMeta('import_preset', preset.name);

      report(ImportPhase.done, totalDocs, totalDocs, '完成');
      return ImportOutcome(
        rows: rows,
        profileDocs: profileDocs,
        recordDocs: recordDocs,
        elapsed: sw.elapsed,
        cancelled: false,
      );
    } on ImportCancelled {
      try {
        await rag.flush();
      } catch (_) {}
      return ImportOutcome(
        rows: rows,
        profileDocs: profileDocs,
        recordDocs: recordDocs,
        elapsed: sw.elapsed,
        cancelled: true,
      );
    }
  }

  Future<Uint8List> _loadBundled() async {
    final data = await rootBundle.load(bundledAsset);
    final raw = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    if (bundledAsset.endsWith('.gz')) {
      return Uint8List.fromList(gzip.decode(raw));
    }
    return raw;
  }

  /// 设备画像文档文本（实现在 RagDocText，构建期工具共用同一实现）。
  static String profileDocText(DeviceSeed s, List<MapEntry<String, int>> brands) =>
      RagDocText.profile(
        device: s.device,
        count: s.count,
        avgWan: s.avgWan,
        minWan: s.minWan,
        maxWan: s.maxWan,
        yearMin: s.yearMin,
        yearMax: s.yearMax,
        brands: brands,
      );

  /// 明细批次文档文本（实现在 RagDocText，构建期工具共用同一实现）。
  static String batchDocText(int batchNo, List<DeviceRecord> rows) =>
      RagDocText.batch(batchNo, rows);

  static Future<Uint8List> readFileBytes(String path) =>
      File(path).readAsBytes();
}
