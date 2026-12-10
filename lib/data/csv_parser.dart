import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fast_gbk/fast_gbk.dart';

/// 轻量、低内存的 CSV 解析器。
///
/// 直接对解码后的整串做一次状态机扫描，按批回调，避免把 18 万行全部
/// 物化成 `List<List<String>>`（那会占用数百 MB）。
class CsvParser {
  CsvParser._();

  /// 自动识别编码：UTF-8(BOM) → UTF-8 → GBK/GB18030。
  static String decodeBytes(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      return utf8.decode(bytes.sublist(3), allowMalformed: true);
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      // 国内招标数据多为 GBK/GB18030
      try {
        return gbk.decode(bytes);
      } catch (_) {
        return utf8.decode(bytes, allowMalformed: true);
      }
    }
  }

  /// 分批异步解析：每 [batchSize] 行回调一次，回调内可安全 await。
  static Future<int> forEachRowBatched(
    String text,
    FutureOr<void> Function(List<List<String>> batch) onBatch, {
    int batchSize = 400,
  }) async {
    final n = text.length;
    var i = 0;
    final field = StringBuffer();
    var row = <String>[];
    var inQuotes = false;
    var total = 0;
    var batch = <List<String>>[];

    void emit() {
      if (row.isEmpty && field.isEmpty) return;
      row.add(field.toString().trim());
      field.clear();
      var allEmpty = true;
      for (final c in row) {
        if (c.isNotEmpty) {
          allEmpty = false;
          break;
        }
      }
      if (!allEmpty) {
        batch.add(List<String>.unmodifiable(row));
        total++;
      }
      row = <String>[];
    }

    while (i < n) {
      while (i < n && batch.length < batchSize) {
        final ch = text.codeUnitAt(i);
        i++;
        if (inQuotes) {
          if (ch == 0x22) {
            if (i < n && text.codeUnitAt(i) == 0x22) {
              field.writeCharCode(0x22);
              i++;
            } else {
              inQuotes = false;
            }
          } else {
            field.writeCharCode(ch);
          }
          continue;
        }
        if (ch == 0x22) {
          inQuotes = true;
        } else if (ch == 0x2C) {
          row.add(field.toString().trim());
          field.clear();
        } else if (ch == 0x0A) {
          emit();
        } else if (ch == 0x0D) {
          // 忽略 \r，由 \n 触发换行
        } else {
          field.writeCharCode(ch);
        }
      }
      if (batch.isNotEmpty) {
        final chunk = batch;
        batch = <List<String>>[];
        await onBatch(chunk);
      }
    }
    emit();
    if (batch.isNotEmpty) await onBatch(batch);
    return total;
  }

  /// 仅统计行数（用于进度条预估）。
  static int countRows(String text) {
    var n = 0;
    var inQuotes = false;
    for (var i = 0; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (c == 0x22) inQuotes = !inQuotes;
      if (c == 0x0A && !inQuotes) n++;
    }
    return n;
  }
}
