import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:medprice_rag/core/formatters.dart';
import 'package:medprice_rag/data/csv_parser.dart';
import 'package:medprice_rag/data/models/device_record.dart';

void main() {
  group('CsvParser', () {
    test('解析引号、逗号与 CRLF', () async {
      const text = 'a,b,c\r\n1,"含,逗号","含""引号"""\r\n2,普通,值\r\n';
      final rows = <List<String>>[];
      await CsvParser.forEachRowBatched(text, (batch) {
        rows.addAll(batch);
      }, batchSize: 2);
      expect(rows.length, 3);
      expect(rows[1][1], '含,逗号');
      expect(rows[1][2], '含"引号"');
      expect(rows[2][2], '值');
    });

    test('跳过空行', () async {
      const text = 'h1,h2\n\n1,2\n\n';
      final rows = <List<String>>[];
      await CsvParser.forEachRowBatched(text, (b) => rows.addAll(b));
      expect(rows.length, 2);
    });

    test('GBK 自动解码', () {
      // “设备名称” 的 GBK 编码
      final bytes = Uint8List.fromList(
          [0xC9, 0xE8, 0xB1, 0xB8, 0xC3, 0xFB, 0xB3, 0xC6]);
      expect(CsvParser.decodeBytes(bytes), '设备名称');
    });
  });

  group('DeviceRecord', () {
    final cols = CsvColumns(
      seq: 0,
      device: 1,
      brand: 2,
      model: 3,
      buyer: 4,
      supplier: 5,
      date: 6,
      amountYuan: 7,
      amountWan: 8,
    );

    test('解析金额与日期', () {
      final r = DeviceRecord.fromRow(
        ['1', '彩超', '迈瑞', 'Resona 7', '某医院', '某公司', '2024-03-18',
          '512000', '51.2', ''],
        cols,
      );
      expect(r.device, '彩超');
      expect(r.brand, '迈瑞');
      expect(r.dealDate, '2024-03-18');
      expect(r.year, 2024);
      expect(r.amountWan, closeTo(51.2, 1e-6));
      expect(r.amountYuan, closeTo(512000, 1e-6));
      expect(r.toRagLine(), contains('51.2万元'));
    });

    test('“略”按空值处理，异常日期被丢弃', () {
      final r = DeviceRecord.fromRow(
        ['2', '监护仪', '略', '', '某医院', '', '1900-01-00', 'abc', '3.5', ''],
        cols,
      );
      expect(r.brand, '');
      expect(r.dealDate, '');
      expect(r.year, isNull);
      expect(r.amountWan, 3.5);
    });

    test('仅有元金额时换算万元', () {
      final r = DeviceRecord.fromRow(
        ['3', 'CT', 'GE', 'Revolution', '某医院', '某公司', '2023/5/6', '1200000',
          '', ''],
        cols,
      );
      expect(r.amountWan, closeTo(120, 1e-6));
      expect(r.dealDate, '2023-05-06');
    });
  });

  group('Fmt', () {
    test('中位数', () {
      expect(Fmt.median([1, 2, 3, 4]), closeTo(2.5, 1e-9));
      expect(Fmt.median([5]), 5);
      expect(Fmt.median([]), isNull);
    });

    test('金额展示', () {
      expect(Fmt.wan(51.2), '51.2 万元');
      expect(Fmt.wan(1500), '1500 万元');
      expect(Fmt.wan(25000), '2.50 亿元');
      expect(Fmt.wan(0.05), '500 元');
    });
  });
}
