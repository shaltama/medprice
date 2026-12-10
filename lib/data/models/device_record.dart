/// 数据集中一条中标记录。
class DeviceRecord {
  final int? id;
  final int seq;
  final String device;
  final String brand;
  final String model;
  final String buyer;
  final String supplier;
  /// yyyy-MM-dd，无法解析时为空串
  final String dealDate;
  final int? year;
  /// 万元
  final double? amountWan;
  /// 元
  final double? amountYuan;

  const DeviceRecord({
    this.id,
    required this.seq,
    required this.device,
    required this.brand,
    required this.model,
    required this.buyer,
    required this.supplier,
    required this.dealDate,
    required this.year,
    required this.amountWan,
    required this.amountYuan,
  });

  static const _placeholders = {'略', '无', '不详', '-', '—', '/', '未知'};

  static String _clean(String? v) {
    final s = (v ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
    if (_placeholders.contains(s)) return '';
    return s;
  }

  static double? _parseNum(String? v) {
    if (v == null) return null;
    var s = v.trim().replaceAll(',', '').replaceAll('，', '');
    if (s.isEmpty) return null;
    final m = RegExp(r'-?\d+(\.\d+)?').firstMatch(s);
    if (m == null) return null;
    final d = double.tryParse(m.group(0)!);
    if (d == null || !d.isFinite) return null;
    return d;
  }

  /// 解析 yyyy-MM-dd / yyyy/M/d / yyyy年M月d日
  static String _parseDate(String? v) {
    if (v == null) return '';
    final s = v.trim();
    final m = RegExp(r'(\d{4})\s*[-/.年]\s*(\d{1,2})\s*[-/.月]\s*(\d{1,2})')
        .firstMatch(s);
    if (m == null) return '';
    final y = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final d = int.parse(m.group(3)!);
    if (y < 1990 || y > 2100) return '';
    if (mo < 1 || mo > 12) return '';
    if (d < 1 || d > 31) return '';
    final mm = mo.toString().padLeft(2, '0');
    final dd = d.toString().padLeft(2, '0');
    return '$y-$mm-$dd';
  }

  static int? _yearOf(String iso) {
    if (iso.length < 4) return null;
    return int.tryParse(iso.substring(0, 4));
  }

  /// 从 CSV 行构造；行格式见 [CsvColumns]。
  factory DeviceRecord.fromRow(List<String> row, CsvColumns cols) {
    String at(int? i) {
      if (i == null || i < 0 || i >= row.length) return '';
      return row[i];
    }

    final date = _parseDate(at(cols.date));
    var yuan = _parseNum(at(cols.amountYuan));
    var wan = _parseNum(at(cols.amountWan));
    if (wan == null && yuan != null) wan = yuan / 10000;
    if (yuan == null && wan != null) yuan = wan * 10000;
    if (wan != null && wan <= 0) {
      wan = null;
      yuan = null;
    }

    return DeviceRecord(
      seq: int.tryParse(_clean(at(cols.seq))) ?? 0,
      device: _clean(at(cols.device)),
      brand: _clean(at(cols.brand)),
      model: _clean(at(cols.model)),
      buyer: _clean(at(cols.buyer)),
      supplier: _clean(at(cols.supplier)),
      dealDate: date,
      year: _yearOf(date),
      amountWan: wan,
      amountYuan: yuan,
    );
  }

  factory DeviceRecord.fromMap(Map<String, Object?> m) => DeviceRecord(
        id: m['id'] as int?,
        seq: (m['seq'] as int?) ?? 0,
        device: (m['device'] as String?) ?? '',
        brand: (m['brand'] as String?) ?? '',
        model: (m['model'] as String?) ?? '',
        buyer: (m['buyer'] as String?) ?? '',
        supplier: (m['supplier'] as String?) ?? '',
        dealDate: (m['deal_date'] as String?) ?? '',
        year: m['year'] as int?,
        amountWan: (m['amount_wan'] as num?)?.toDouble(),
        amountYuan: (m['amount_yuan'] as num?)?.toDouble(),
      );

  Map<String, Object?> toMap() => {
        'seq': seq,
        'device': device,
        'brand': brand,
        'model': model,
        'buyer': buyer,
        'supplier': supplier,
        'deal_date': dealDate,
        'year': year,
        'amount_wan': amountWan,
        'amount_yuan': amountYuan,
      };

  /// 用于向量化的单行文本（一行即一条记录，便于检索后原样展示）。
  String toRagLine() {
    final parts = <String>[
      if (dealDate.isNotEmpty) dealDate,
      device.isEmpty ? '设备未知' : device,
      if (brand.isNotEmpty) brand,
      if (model.isNotEmpty) model,
      if (buyer.isNotEmpty) '采购:$buyer',
      if (supplier.isNotEmpty) '中标:$supplier',
      if (amountWan != null) '${_wanText(amountWan!)}万元',
    ];
    return parts.join('｜');
  }

  static String _wanText(double v) =>
      v >= 1000 ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  String toDisplayRow() {
    return '${dealDate.isEmpty ? '—' : dealDate} · ${device.isEmpty ? '—' : device}'
        '${brand.isEmpty ? '' : ' · $brand'}'
        '${model.isEmpty ? '' : ' $model'}'
        ' · ${buyer.isEmpty ? '—' : buyer}'
        ' · ${amountWan == null ? '金额未知' : '${amountWan!.toStringAsFixed(1)} 万元'}';
  }
}

/// CSV 列索引映射（按表头名称定位，容忍列顺序变化）。
class CsvColumns {
  final int? seq;
  final int device;
  final int brand;
  final int model;
  final int buyer;
  final int supplier;
  final int date;
  final int amountYuan;
  final int amountWan;

  const CsvColumns({
    this.seq,
    required this.device,
    required this.brand,
    required this.model,
    required this.buyer,
    required this.supplier,
    required this.date,
    required this.amountYuan,
    required this.amountWan,
  });

  static int? _find(List<String> header, List<String> candidates) {
    for (var i = 0; i < header.length; i++) {
      final h = header[i].trim().replaceAll(' ', '');
      for (final c in candidates) {
        if (h == c) return i;
      }
    }
    for (var i = 0; i < header.length; i++) {
      final h = header[i].trim().replaceAll(' ', '');
      for (final c in candidates) {
        if (h.contains(c)) return i;
      }
    }
    return null;
  }

  static CsvColumns? fromHeader(List<String> header) {
    final device = _find(header, ['设备名称', '设备', '产品名称', '名称']);
    if (device == null) return null;
    final wan = _find(header, ['中标金额（万元）', '中标金额(万元)', '金额（万元）', '万元']);
    var yuan = _find(header, ['中标金额', '成交金额', '金额']);
    if (yuan != null && wan != null && yuan == wan) yuan = null;
    return CsvColumns(
      seq: _find(header, ['序号']),
      device: device,
      brand: _find(header, ['品牌']) ?? -1,
      model: _find(header, ['型号', '规格型号']) ?? -1,
      buyer: _find(header, ['采购单位', '采购人', '招标人']) ?? -1,
      supplier: _find(header, ['中标单位', '中标供应商', '供应商', '成交供应商']) ?? -1,
      date: _find(header, ['中标日期', '成交日期', '日期', '公告日期']) ?? -1,
      amountYuan: yuan ?? -1,
      amountWan: wan ?? -1,
    );
  }

  bool get hasAmount => amountWan >= 0 || amountYuan >= 0;
}
