import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/formatters.dart';
import '../../data/models/device_record.dart';

/// 原始明细筛选表：展示工具返回的中标记录，可按设备/品牌/型号筛选、按日期或金额排序。
class DetailTablePage extends StatefulWidget {
  const DetailTablePage({
    super.key,
    required this.rows,
    this.totalMatched = 0,
  });

  final List<DeviceRecord> rows;

  /// 满足查询条件的总条数（可能大于 rows.length）。
  final int totalMatched;

  @override
  State<DetailTablePage> createState() => _DetailTablePageState();
}

enum _SortBy { dateDesc, amountDesc, amountAsc }

class _DetailTablePageState extends State<DetailTablePage> {
  final _device = TextEditingController();
  final _model = TextEditingController();
  String? _brand;
  _SortBy _sort = _SortBy.dateDesc;

  @override
  void dispose() {
    _device.dispose();
    _model.dispose();
    super.dispose();
  }

  List<String> get _brands {
    final counter = <String, int>{};
    for (final r in widget.rows) {
      if (r.brand.isEmpty) continue;
      counter[r.brand] = (counter[r.brand] ?? 0) + 1;
    }
    final list = counter.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return list.map((e) => e.key).toList(growable: false);
  }

  List<DeviceRecord> get _filtered {
    final d = _device.text.trim();
    final m = _model.text.trim();
    final out = widget.rows.where((r) {
      if (_brand != null && r.brand != _brand) return false;
      if (d.isNotEmpty && !r.device.contains(d)) return false;
      if (m.isNotEmpty &&
          !r.model.contains(m) &&
          !r.brand.contains(m)) {
        return false;
      }
      return true;
    }).toList();

    int cmpDate(DeviceRecord a, DeviceRecord b) =>
        b.dealDate.compareTo(a.dealDate);
    switch (_sort) {
      case _SortBy.dateDesc:
        out.sort(cmpDate);
      case _SortBy.amountDesc:
        out.sort((a, b) => (b.amountWan ?? -1).compareTo(a.amountWan ?? -1));
      case _SortBy.amountAsc:
        out.sort((a, b) => (a.amountWan ?? 1e18).compareTo(b.amountWan ?? 1e18));
    }
    return out;
  }

  String _toCsv(List<DeviceRecord> rows) {
    String esc(String v) =>
        v.contains(',') || v.contains('"') || v.contains('\n')
            ? '"${v.replaceAll('"', '""')}"'
            : v;
    final b = StringBuffer('设备名称,品牌,型号,采购单位,中标单位,中标日期,中标金额(万元)\n');
    for (final r in rows) {
      b.writeln([
        r.device,
        r.brand,
        r.model,
        r.buyer,
        r.supplier,
        r.dealDate,
        r.amountWan == null ? '' : r.amountWan!.toStringAsFixed(2),
      ].map(esc).join(','));
    }
    return b.toString();
  }

  Future<void> _copyCsv(List<DeviceRecord> rows) async {
    if (rows.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: _toCsv(rows)));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已复制 ${rows.length} 行 CSV 到剪贴板')),
    );
  }

  void _showRecord(DeviceRecord r) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                r.device.isEmpty ? '未命名设备' : r.device,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              _kv('品牌', r.brand),
              _kv('型号', r.model),
              _kv('采购单位', r.buyer),
              _kv('中标单位', r.supplier),
              _kv('中标日期', r.dealDate),
              _kv('中标金额',
                  r.amountWan == null ? '—' : '${Fmt.num2(r.amountWan)} 万元'),
              _kv('金额（元）',
                  r.amountYuan == null ? '—' : Fmt.int0(r.amountYuan!)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _kv(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(k,
                style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B7C84))),
          ),
          Expanded(
            child: SelectableText(
              v.isEmpty ? '—' : v,
              style: const TextStyle(fontSize: 13, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _filtered;
    final total = widget.totalMatched > widget.rows.length
        ? widget.totalMatched
        : widget.rows.length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('原始明细'),
        actions: [
          IconButton(
            tooltip: '复制筛选结果 CSV',
            onPressed: rows.isEmpty ? null : () => _copyCsv(rows),
            icon: const Icon(Icons.copy_all_outlined, size: 20),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          _FilterBar(
            device: _device,
            model: _model,
            brands: _brands,
            brand: _brand,
            sort: _sort,
            onChanged: () => setState(() {}),
            onBrand: (v) => setState(() => _brand = v),
            onSort: (v) => setState(() => _sort = v),
          ),
          Container(
            width: double.infinity,
            color: const Color(0xFFF3F6F8),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Text(
              [
                rows.length == widget.rows.length
                    ? '显示 ${rows.length} 条'
                    : '筛选后 ${rows.length} 条 / 已载入 ${widget.rows.length} 条',
                if (total > widget.rows.length)
                  '（命中 $total 条，仅载入前 ${widget.rows.length} 条）',
              ].join(' '),
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF5B6B73)),
            ),
          ),
          Expanded(
            child: rows.isEmpty
                ? const Center(
                    child: Text('没有符合条件的记录',
                        style: TextStyle(fontSize: 13, color: Color(0xFF8B9AA2))),
                  )
                : Scrollbar(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.vertical,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                        child: DataTable(
                          headingRowHeight: 40,
                          dataRowMinHeight: 38,
                          dataRowMaxHeight: 52,
                          columnSpacing: 18,
                          headingTextStyle: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF1B2B33),
                          ),
                          dataTextStyle: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF243642),
                          ),
                          columns: const [
                            DataColumn(label: Text('日期')),
                            DataColumn(label: Text('设备名称')),
                            DataColumn(label: Text('品牌')),
                            DataColumn(label: Text('型号')),
                            DataColumn(label: Text('采购单位')),
                            DataColumn(label: Text('中标单位')),
                            DataColumn(label: Text('金额(万元)'), numeric: true),
                          ],
                          rows: rows
                              .map((r) => DataRow(
                                    onSelectChanged: (_) => _showRecord(r),
                                    cells: [
                                      DataCell(Text(r.dealDate.isEmpty
                                          ? '—'
                                          : r.dealDate)),
                                      DataCell(ConstrainedBox(
                                        constraints:
                                            const BoxConstraints(maxWidth: 170),
                                        child: Text(
                                          r.device.isEmpty ? '—' : r.device,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      )),
                                      DataCell(Text(
                                          r.brand.isEmpty ? '—' : r.brand)),
                                      DataCell(Text(
                                          r.model.isEmpty ? '—' : r.model)),
                                      DataCell(ConstrainedBox(
                                        constraints:
                                            const BoxConstraints(maxWidth: 190),
                                        child: Text(
                                          r.buyer.isEmpty ? '—' : r.buyer,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      )),
                                      DataCell(ConstrainedBox(
                                        constraints:
                                            const BoxConstraints(maxWidth: 190),
                                        child: Text(
                                          r.supplier.isEmpty ? '—' : r.supplier,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      )),
                                      DataCell(Text(
                                        r.amountWan == null
                                            ? '—'
                                            : Fmt.num2(r.amountWan),
                                      )),
                                    ],
                                  ))
                              .toList(),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.device,
    required this.model,
    required this.brands,
    required this.brand,
    required this.sort,
    required this.onChanged,
    required this.onBrand,
    required this.onSort,
  });

  final TextEditingController device;
  final TextEditingController model;
  final List<String> brands;
  final String? brand;
  final _SortBy sort;
  final VoidCallback onChanged;
  final ValueChanged<String?> onBrand;
  final ValueChanged<_SortBy> onSort;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: device,
                  onChanged: (_) => onChanged(),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: '设备名称',
                    hintStyle: TextStyle(fontSize: 12.5),
                    prefixIcon: Icon(Icons.search, size: 17),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: model,
                  onChanged: (_) => onChanged(),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: '型号 / 品牌',
                    hintStyle: TextStyle(fontSize: 12.5),
                    prefixIcon: Icon(Icons.memory, size: 17),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String?>(
                  initialValue: brand,
                  isDense: true,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: '品牌',
                    labelStyle: TextStyle(fontSize: 12),
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('全部品牌', style: TextStyle(fontSize: 12.5)),
                    ),
                    ...brands.map((b) => DropdownMenuItem<String?>(
                          value: b,
                          child: Text(b, style: const TextStyle(fontSize: 12.5)),
                        )),
                  ],
                  onChanged: onBrand,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<_SortBy>(
                  initialValue: sort,
                  isDense: true,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: '排序',
                    labelStyle: TextStyle(fontSize: 12),
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  items: const [
                    DropdownMenuItem(
                        value: _SortBy.dateDesc,
                        child: Text('日期最新', style: TextStyle(fontSize: 12.5))),
                    DropdownMenuItem(
                        value: _SortBy.amountDesc,
                        child: Text('金额最高', style: TextStyle(fontSize: 12.5))),
                    DropdownMenuItem(
                        value: _SortBy.amountAsc,
                        child: Text('金额最低', style: TextStyle(fontSize: 12.5))),
                  ],
                  onChanged: (v) => onSort(v ?? _SortBy.dateDesc),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
