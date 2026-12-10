// RAG 文档文本构造（纯 Dart，无 Flutter 依赖）。
//
// 之所以单独成文件：构建期工具 `tool/dump_docs.dart` 需要在纯 Dart VM 下运行，
// 以便离线预计算向量；它必须与 App 运行时使用**完全相同**的文本，否则缓存无法命中。
import 'models/device_record.dart';

class RagDocText {
  RagDocText._();

  /// 设备画像文档。参数全部为原始类型，保证本文件不依赖 Flutter/sqflite。
  static String profile({
    required String device,
    required int count,
    double? avgWan,
    double? minWan,
    double? maxWan,
    int? yearMin,
    int? yearMax,
    List<MapEntry<String, int>> brands = const [],
  }) {
    final b = StringBuffer('【设备画像｜$device】');
    b.write('样本 $count 条');
    if (yearMin != null) {
      b.write('（$yearMin~$yearMax 年）');
    }
    if (avgWan != null) {
      b.write('；均价 ${avgWan.toStringAsFixed(1)} 万元');
    }
    if (minWan != null && maxWan != null) {
      b.write('；成交区间 ${minWan.toStringAsFixed(1)}~'
          '${maxWan.toStringAsFixed(1)} 万元');
    }
    if (brands.isNotEmpty) {
      final top = brands.take(6).map((e) => '${e.key}(${e.value})').join('、');
      b.write('；常见品牌：$top');
    }
    b.write('。');
    return b.toString();
  }

  /// 中标明细批次文档。
  static String batch(int batchNo, List<DeviceRecord> rows) {
    final b = StringBuffer('【中标明细·第 $batchNo 批】');
    b.write(rows.map((r) => r.toRagLine()).join('；'));
    return b.toString();
  }
}
