import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medprice_rag/data/models/device_record.dart';
import 'package:medprice_rag/ui/pages/detail_table_page.dart';

DeviceRecord _rec({
  required int id,
  required String device,
  required String brand,
  required String model,
  required String buyer,
  required String supplier,
  required String date,
  required double amount,
}) =>
    DeviceRecord(
      id: id,
      seq: id,
      device: device,
      brand: brand,
      model: model,
      buyer: buyer,
      supplier: supplier,
      dealDate: date,
      year: int.tryParse(date.substring(0, 4)),
      amountWan: amount,
      amountYuan: amount * 10000,
    );

void main() {
  final rows = [
    _rec(
      id: 1,
      device: '彩色多普勒超声诊断仪',
      brand: '迈瑞',
      model: 'Resona 7',
      buyer: '某县人民医院',
      supplier: '某医疗科技有限公司',
      date: '2024-05-11',
      amount: 128.5,
    ),
    _rec(
      id: 2,
      device: '64排CT',
      brand: 'GE',
      model: 'Revolution Maxima',
      buyer: '某市中心医院',
      supplier: '某医疗器械有限公司',
      date: '2024-03-02',
      amount: 860.0,
    ),
    _rec(
      id: 3,
      device: '呼吸机',
      brand: '迈瑞',
      model: 'SV800',
      buyer: '某中医院',
      supplier: '某商贸有限公司',
      date: '2023-11-20',
      amount: 32.4,
    ),
  ];

  testWidgets('明细表展示全部记录并可筛选', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: DetailTablePage(rows: rows, totalMatched: rows.length),
    ));
    await tester.pumpAndSettle();

    expect(find.text('显示 3 条'), findsOneWidget);
    expect(find.text('彩色多普勒超声诊断仪'), findsOneWidget);
    expect(find.text('64排CT'), findsOneWidget);

    // 型号/品牌 关键字筛选：输入 SV800
    await tester.enterText(find.byType(TextField).at(1), 'SV800');
    await tester.pumpAndSettle();
    expect(find.text('筛选后 1 条 / 已载入 3 条'), findsOneWidget);
    expect(find.text('呼吸机'), findsOneWidget);
    expect(find.text('64排CT'), findsNothing);

    // 清空后按品牌筛选（下拉选 GE）
    await tester.enterText(find.byType(TextField).at(1), '');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String?>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('GE').last);
    await tester.pumpAndSettle();
    expect(find.text('筛选后 1 条 / 已载入 3 条'), findsOneWidget);
    expect(find.text('64排CT'), findsOneWidget);
  });

  testWidgets('命中数大于载入数时给出提示', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: DetailTablePage(rows: rows, totalMatched: 1200),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('命中 1200 条'), findsOneWidget);
  });
}
