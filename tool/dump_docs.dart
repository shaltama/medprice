// 构建期工具：把「导入时会给到向量引擎的全部文档文本」导出成 JSONL。
//
// 与 App 内 ImportService 共用同一套构造函数（batchDocText / profileDocText），
// 因此离线算出的向量与手机端 embedding 文本逐字一致。
//
// 用法：dart run tool/dump_docs.dart > build/precomputed/docs.jsonl
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:medprice_rag/data/csv_parser.dart';
import 'package:medprice_rag/data/rag_doc_text.dart';
import 'package:medprice_rag/data/models/device_record.dart';

const _rowsPerDoc = 8;
const _minProfileSamples = 3;
const _topBrands = 6;

Future<void> main(List<String> args) async {
  final csvPath = args.isNotEmpty
      ? args.first
      : 'assets/data/medical_devices.csv.gz';
  final out = args.length > 1 ? args[1] : 'build/precomputed/docs.jsonl';

  final raw = File(csvPath).readAsBytesSync();
  final Uint8List bytes = csvPath.endsWith('.gz')
      ? Uint8List.fromList(gzip.decode(raw))
      : raw;
  final text = CsvParser.decodeBytes(bytes);

  final records = <DeviceRecord>[];
  CsvColumns? cols;
  var headerPending = true;
  await CsvParser.forEachRowBatched(text, (batch) {
    for (final row in batch) {
      if (headerPending) {
        headerPending = false;
        cols = CsvColumns.fromHeader(row);
        if (cols == null) {
          throw const FormatException('未找到「设备名称」列');
        }
        continue;
      }
      final c = cols;
      if (c == null) continue;
      final rec = DeviceRecord.fromRow(row, c);
      if (rec.device.isEmpty) continue;
      records.add(rec);
    }
  });

  final sink = File(out).openWrite();
  var docCount = 0;
  var batchNo = 0;

  // ---- 明细批次（与 App 相同的 8 条/批、同一批号序列）----
  for (var i = 0; i < records.length; i += _rowsPerDoc) {
    final end = i + _rowsPerDoc > records.length ? records.length : i + _rowsPerDoc;
    batchNo++;
    sink.writeln(jsonEncode({
      't': 'batch',
      'n': batchNo,
      'text': RagDocText.batch(batchNo, records.sublist(i, end)),
    }));
    docCount++;
  }

  // ---- 设备画像（等价于 SQL: GROUP BY device HAVING count>=3）----
  final byDevice = <String, List<DeviceRecord>>{};
  for (final r in records) {
    (byDevice[r.device] ??= <DeviceRecord>[]).add(r);
  }
  final seeds = <_Seed>[];
  for (final entry in byDevice.entries) {
    final rows = entry.value;
    if (rows.length < _minProfileSamples) continue;
    final amounts = rows
        .map((e) => e.amountWan)
        .whereType<double>()
        .toList(growable: false);
    final years = rows.map((e) => e.year).whereType<int>().toList(growable: false);
    seeds.add(_Seed(
      device: entry.key,
      count: rows.length,
      avgWan: amounts.isEmpty
          ? null
          : amounts.reduce((a, b) => a + b) / amounts.length,
      minWan: amounts.isEmpty ? null : amounts.reduce((a, b) => a < b ? a : b),
      maxWan: amounts.isEmpty ? null : amounts.reduce((a, b) => a > b ? a : b),
      yearMin: years.isEmpty ? null : years.reduce((a, b) => a < b ? a : b),
      yearMax: years.isEmpty ? null : years.reduce((a, b) => a > b ? a : b),
    ));
  }
  seeds.sort((a, b) => b.count.compareTo(a.count));

  final brandCount = <String, Map<String, int>>{};
  for (final r in records) {
    if (r.brand.isEmpty) continue;
    final m = brandCount[r.device] ??= <String, int>{};
    m[r.brand] = (m[r.brand] ?? 0) + 1;
  }

  for (final s in seeds) {
    final brands = (brandCount[s.device] ?? const <String, int>{})
        .entries
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    sink.writeln(jsonEncode({
      't': 'profile',
      'n': s.device,
      'text': RagDocText.profile(
        device: s.device,
        count: s.count,
        avgWan: s.avgWan,
        minWan: s.minWan,
        maxWan: s.maxWan,
        yearMin: s.yearMin,
        yearMax: s.yearMax,
        brands: brands.take(_topBrands).toList(growable: false),
      ),
    }));
    docCount++;
  }

  await sink.flush();
  await sink.close();
  stderr.writeln('records=${records.length} batchDocs=$batchNo '
      'profiles=${seeds.length} totalDocs=$docCount -> $out');
}


class _Seed {
  _Seed({
    required this.device,
    required this.count,
    this.avgWan,
    this.minWan,
    this.maxWan,
    this.yearMin,
    this.yearMax,
  });

  final String device;
  final int count;
  final double? avgWan;
  final double? minWan;
  final double? maxWan;
  final int? yearMin;
  final int? yearMax;
}
