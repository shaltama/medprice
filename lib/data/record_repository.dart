import 'dart:math' as math;

import 'package:sqflite/sqflite.dart';

import 'db_factory.dart';

import '../core/formatters.dart';
import 'models/device_record.dart';

/// 结构化过滤条件（由大模型工具调用生成，全部参数化查询）。
class RecordFilter {
  final String? device;
  final String? brand;
  final String? buyer;
  final String? supplier;
  final int? yearFrom;
  final int? yearTo;
  final double? minWan;
  final double? maxWan;
  final String? dateFrom;
  final String? dateTo;

  const RecordFilter({
    this.device,
    this.brand,
    this.buyer,
    this.supplier,
    this.yearFrom,
    this.yearTo,
    this.minWan,
    this.maxWan,
    this.dateFrom,
    this.dateTo,
  });

  factory RecordFilter.fromJson(Map<String, dynamic> j) {
    String? s(String k) {
      final v = j[k];
      if (v == null) return null;
      final t = v.toString().trim();
      return t.isEmpty ? null : t;
    }

    int? i(String k) {
      final v = j[k];
      if (v == null) return null;
      if (v is num) return v.toInt();
      return int.tryParse(v.toString());
    }

    double? d(String k) {
      final v = j[k];
      if (v == null) return null;
      if (v is num) return v.toDouble();
      return double.tryParse(v.toString());
    }

    return RecordFilter(
      device: s('device'),
      brand: s('brand'),
      buyer: s('buyer'),
      supplier: s('supplier'),
      yearFrom: i('yearFrom'),
      yearTo: i('yearTo'),
      minWan: d('minWan'),
      maxWan: d('maxWan'),
      dateFrom: s('dateFrom'),
      dateTo: s('dateTo'),
    );
  }

  bool get isEmpty =>
      device == null &&
      brand == null &&
      buyer == null &&
      supplier == null &&
      yearFrom == null &&
      yearTo == null &&
      minWan == null &&
      maxWan == null &&
      dateFrom == null &&
      dateTo == null;

  String describe() {
    final parts = <String>[];
    if (device != null) parts.add('设备含「$device」');
    if (brand != null) parts.add('品牌含「$brand」');
    if (buyer != null) parts.add('采购单位含「$buyer」');
    if (supplier != null) parts.add('中标单位含「$supplier」');
    if (yearFrom != null || yearTo != null) {
      parts.add('年份 ${yearFrom ?? '不限'}~${yearTo ?? '不限'}');
    }
    if (minWan != null || maxWan != null) {
      parts.add('金额 ${minWan?.toStringAsFixed(1) ?? '不限'}~${maxWan?.toStringAsFixed(1) ?? '不限'} 万元');
    }
    if (dateFrom != null || dateTo != null) {
      parts.add('日期 ${dateFrom ?? '不限'}~${dateTo ?? '不限'}');
    }
    return parts.isEmpty ? '全部数据' : parts.join('，');
  }
}

class GroupStat {
  final String key;
  final int count;
  final double? avgWan;
  final double? minWan;
  final double? maxWan;

  const GroupStat({
    required this.key,
    required this.count,
    this.avgWan,
    this.minWan,
    this.maxWan,
  });
}

class QueryResult {
  final RecordFilter filter;
  final int totalMatched;
  final int withAmount;
  final double? avgWan;
  final double? medianWan;
  final double? minWan;
  final double? maxWan;
  final double? sumWan;
  final List<DeviceRecord> rows;
  final List<GroupStat> groups;
  final String? groupBy;
  final String? note;

  const QueryResult({
    required this.filter,
    required this.totalMatched,
    required this.withAmount,
    this.avgWan,
    this.medianWan,
    this.minWan,
    this.maxWan,
    this.sumWan,
    this.rows = const [],
    this.groups = const [],
    this.groupBy,
    this.note,
  });

  String toToolText({int maxRows = 20, int maxGroups = 15}) {
    final b = StringBuffer();
    b.writeln('筛选条件：${filter.describe()}');
    b.writeln('命中记录：$totalMatched 条（其中有金额 $withAmount 条）');
    if (withAmount > 0) {
      b.writeln(
        '金额统计（万元）：均值 ${Fmt.num2(avgWan)}｜中位数 ${Fmt.num2(medianWan)}'
        '｜最低 ${Fmt.num2(minWan)}｜最高 ${Fmt.num2(maxWan)}'
        '${sumWan == null ? '' : '｜合计 ${Fmt.num2(sumWan)}'}',
      );
    } else {
      b.writeln('金额统计：该筛选条件下没有可用金额字段。');
    }
    if (groups.isNotEmpty) {
      b.writeln('');
      b.writeln('分组（按${groupLabel(groupBy)}，取前 ${groups.length} 组）：');
      b.writeln('| 分组 | 数量 | 均价(万元) | 最低 | 最高 |');
      b.writeln('|---|---|---|---|---|');
      for (final g in groups) {
        b.writeln(
          '| ${g.key} | ${g.count} | ${Fmt.num2(g.avgWan)} | '
          '${Fmt.num2(g.minWan)} | ${Fmt.num2(g.maxWan)} |',
        );
      }
    }
    if (rows.isNotEmpty) {
      b.writeln('');
      b.writeln('明细（最多 $maxRows 条，按金额降序）：');
      b.writeln('| 日期 | 设备 | 品牌 | 型号 | 采购单位 | 中标单位 | 金额(万元) |');
      b.writeln('|---|---|---|---|---|---|---|');
      for (final r in rows.take(maxRows)) {
        b.writeln(
          '| ${r.dealDate.isEmpty ? '—' : r.dealDate} | ${_cell(r.device)} | '
          '${_cell(r.brand)} | ${_cell(r.model)} | ${_cell(r.buyer)} | '
          '${_cell(r.supplier)} | ${Fmt.num2(r.amountWan)} |',
        );
      }
      if (totalMatched > rows.length) {
        b.writeln('（仅展示前 ${rows.length} 条）');
      }
    }
    if (note != null) {
      b.writeln('');
      b.writeln('提示：$note');
    }
    return b.toString();
  }

  static String _cell(String s) => s.isEmpty ? '—' : s.replaceAll('|', '/');

  static String groupLabel(String? g) => switch (g) {
        'brand' => '品牌',
        'device' => '设备名称',
        'year' => '年份',
        'buyer' => '采购单位',
        'supplier' => '中标单位',
        _ => '分组',
      };
}

class DatasetStats {
  final int total;
  final int devices;
  final int brands;
  final int buyers;
  final int? yearMin;
  final int? yearMax;
  final int withAmount;
  final double? medianWan;

  const DatasetStats({
    required this.total,
    required this.devices,
    required this.brands,
    required this.buyers,
    this.yearMin,
    this.yearMax,
    required this.withAmount,
    this.medianWan,
  });

  static const empty = DatasetStats(
    total: 0,
    devices: 0,
    brands: 0,
    buyers: 0,
    withAmount: 0,
  );
}

/// 设备画像种子（用于生成向量文档）。
class DeviceSeed {
  final String device;
  final int count;
  final double? avgWan;
  final double? minWan;
  final double? maxWan;
  final int? yearMin;
  final int? yearMax;

  const DeviceSeed({
    required this.device,
    required this.count,
    this.avgWan,
    this.minWan,
    this.maxWan,
    this.yearMin,
    this.yearMax,
  });
}

class RecordRepository {
  static const _dbName = 'medprice.sqlite';
  static const _table = 'records';

  Database? _db;

  Future<Database> get db async {
    final existing = _db;
    if (existing != null) return existing;
    await ensureDatabaseFactory();
    final path = await databasePath(_dbName);
    final database = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $_table (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            seq INTEGER,
            device TEXT NOT NULL,
            brand TEXT,
            model TEXT,
            buyer TEXT,
            supplier TEXT,
            deal_date TEXT,
            year INTEGER,
            amount_wan REAL,
            amount_yuan REAL
          )
        ''');
        await db.execute('CREATE INDEX idx_device ON $_table(device)');
        await db.execute('CREATE INDEX idx_brand ON $_table(brand)');
        await db.execute('CREATE INDEX idx_year ON $_table(year)');
        await db.execute('CREATE INDEX idx_amount ON $_table(amount_wan)');
        await db.execute('CREATE INDEX idx_date ON $_table(deal_date)');
        await db.execute('''
          CREATE TABLE meta (
            key TEXT PRIMARY KEY,
            value TEXT
          )
        ''');
      },
    );
    _db = database;
    return database;
  }

  Future<void> setMeta(String key, String value) async {
    final d = await db;
    await d.insert('meta', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<String?> getMeta(String key) async {
    final d = await db;
    final rows = await d.query('meta',
        columns: ['value'], where: 'key = ?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<int> count() async {
    final d = await db;
    final r = await d.rawQuery('SELECT COUNT(*) AS c FROM $_table');
    return (r.first['c'] as int?) ?? 0;
  }

  /// 批量写入（每批一个事务，18 万行约需 10~20 秒）。
  Future<void> insertBatch(List<DeviceRecord> records) async {
    if (records.isEmpty) return;
    final d = await db;
    final batch = d.batch();
    for (final r in records) {
      batch.insert(_table, r.toMap());
    }
    await batch.commit(noResult: true);
  }

  Future<void> clear() async {
    final d = await db;
    await d.delete(_table);
    await d.delete('meta');
    await d.execute('DELETE FROM sqlite_sequence WHERE name = ?', [_table]);
  }

  Future<DatasetStats> stats() async {
    final d = await db;
    final r = await d.rawQuery('''
      SELECT COUNT(*) AS c,
             COUNT(DISTINCT device) AS dv,
             COUNT(DISTINCT brand) AS db,
             COUNT(DISTINCT buyer) AS dbu,
             MIN(year) AS y0, MAX(year) AS y1,
             SUM(CASE WHEN amount_wan IS NOT NULL THEN 1 ELSE 0 END) AS wa
      FROM $_table
    ''');
    if (r.isEmpty || (r.first['c'] as int? ?? 0) == 0) return DatasetStats.empty;
    final m = r.first;
    final wa = (m['wa'] as int?) ?? 0;
    double? median;
    if (wa > 0) {
      final am = await d.rawQuery(
        'SELECT amount_wan FROM $_table WHERE amount_wan IS NOT NULL ORDER BY amount_wan LIMIT 40001',
      );
      final vals = am
          .map((e) => (e['amount_wan'] as num?)?.toDouble())
          .whereType<double>()
          .toList();
      median = Fmt.median(vals);
    }
    return DatasetStats(
      total: (m['c'] as int?) ?? 0,
      devices: (m['dv'] as int?) ?? 0,
      brands: (m['db'] as int?) ?? 0,
      buyers: (m['dbu'] as int?) ?? 0,
      yearMin: m['y0'] as int?,
      yearMax: m['y1'] as int?,
      withAmount: wa,
      medianWan: median,
    );
  }

  String _where(RecordFilter f, List<Object?> args) {
    final parts = <String>[];
    void like(String col, String? v) {
      if (v == null) return;
      parts.add("$col LIKE ? ESCAPE '\\'");
      args.add('%${_escapeLike(v)}%');
    }

    like('device', f.device);
    like('brand', f.brand);
    like('buyer', f.buyer);
    like('supplier', f.supplier);
    if (f.yearFrom != null) {
      parts.add('year >= ?');
      args.add(f.yearFrom);
    }
    if (f.yearTo != null) {
      parts.add('year <= ?');
      args.add(f.yearTo);
    }
    if (f.minWan != null) {
      parts.add('amount_wan >= ?');
      args.add(f.minWan);
    }
    if (f.maxWan != null) {
      parts.add('amount_wan <= ?');
      args.add(f.maxWan);
    }
    if (f.dateFrom != null) {
      parts.add('deal_date >= ?');
      args.add(f.dateFrom);
    }
    if (f.dateTo != null) {
      parts.add('deal_date <= ?');
      args.add(f.dateTo);
    }
    return parts.isEmpty ? '' : 'WHERE ${parts.join(' AND ')}';
  }

  static String _escapeLike(String s) =>
      s.replaceAll('\\', '\\\\').replaceAll('%', '\\%').replaceAll('_', '\\_');

  Future<QueryResult> query(
    RecordFilter filter, {
    String aggregate = 'list',
    String? groupBy,
    int limit = 20,
  }) async {
    final d = await db;
    final args = <Object?>[];
    final where = _where(filter, args);

    final sumRow = await d.rawQuery('''
      SELECT COUNT(*) AS c,
             SUM(CASE WHEN amount_wan IS NOT NULL THEN 1 ELSE 0 END) AS wa,
             AVG(amount_wan) AS a, MIN(amount_wan) AS mn,
             MAX(amount_wan) AS mx, SUM(amount_wan) AS s
      FROM $_table $where
    ''', args);
    final sr = sumRow.first;
    final total = (sr['c'] as int?) ?? 0;
    final withAmount = (sr['wa'] as int?) ?? 0;

    double? median;
    if (withAmount > 0 && withAmount <= 40000) {
      final am = await d.rawQuery(
        'SELECT amount_wan FROM $_table '
        '${where.isEmpty ? 'WHERE' : '$where AND'} amount_wan IS NOT NULL '
        'LIMIT 40001',
        args,
      );
      median = Fmt.median(
        am.map((e) => (e['amount_wan'] as num?)?.toDouble()).whereType<double>().toList(),
      );
    }

    var rows = <DeviceRecord>[];
    var groups = <GroupStat>[];
    String? note;

    final safeLimit = limit.clamp(1, 200);

    if (groupBy != null) {
      final col = switch (groupBy) {
        'brand' => 'brand',
        'device' => 'device',
        'year' => 'year',
        'buyer' => 'buyer',
        'supplier' => 'supplier',
        _ => 'brand',
      };
      final keyExpr = col == 'year' ? "CAST(year AS TEXT)" : "CASE WHEN $col = '' THEN '未标注' ELSE $col END";
      final g = await d.rawQuery('''
        SELECT $keyExpr AS k, COUNT(*) AS c, AVG(amount_wan) AS a,
               MIN(amount_wan) AS mn, MAX(amount_wan) AS mx
        FROM $_table $where
        GROUP BY k
        ORDER BY c DESC
        LIMIT $safeLimit
      ''', args);
      groups = g
          .map((e) => GroupStat(
                key: (e['k'] as String?) ?? '—',
                count: (e['c'] as int?) ?? 0,
                avgWan: (e['a'] as num?)?.toDouble(),
                minWan: (e['mn'] as num?)?.toDouble(),
                maxWan: (e['mx'] as num?)?.toDouble(),
              ))
          .toList();
    } else if (aggregate == 'list' || aggregate == 'top') {
      final order = aggregate == 'top' ? 'amount_wan DESC' : 'deal_date DESC, amount_wan DESC';
      final r = await d.rawQuery(
        'SELECT * FROM $_table $where ORDER BY $order LIMIT $safeLimit',
        args,
      );
      rows = r.map(DeviceRecord.fromMap).toList();
    }

    if (total > 0 && total <= 3 && rows.isEmpty && groups.isEmpty) {
      final r = await d.rawQuery('SELECT * FROM $_table $where LIMIT 5', args);
      rows = r.map(DeviceRecord.fromMap).toList();
    }

    if (withAmount == 0 && total > 0) {
      note = '这些记录缺少金额字段，只能给出项目信息，无法给出价格。';
    } else if (median == null && withAmount > 40000) {
      note = '金额样本超过 4 万条，中位数按前 4 万条排序估算。';
    }

    return QueryResult(
      filter: filter,
      totalMatched: total,
      withAmount: withAmount,
      avgWan: (sr['a'] as num?)?.toDouble(),
      medianWan: median,
      minWan: (sr['mn'] as num?)?.toDouble(),
      maxWan: (sr['mx'] as num?)?.toDouble(),
      sumWan: (sr['s'] as num?)?.toDouble(),
      rows: rows,
      groups: groups,
      groupBy: groupBy,
      note: note,
    );
  }

  /// 分页读取（供向量化使用），按 id 升序保证可续传。
  Future<List<DeviceRecord>> page({
    required int offset,
    required int limit,
  }) async {
    final d = await db;
    final r = await d.rawQuery(
      'SELECT * FROM $_table ORDER BY id ASC LIMIT ? OFFSET ?',
      [limit, offset],
    );
    return r.map(DeviceRecord.fromMap).toList();
  }

  Future<List<DeviceSeed>> deviceSeeds({
    int minSamples = 3,
    int limit = 3000,
  }) async {
    final d = await db;
    final r = await d.rawQuery('''
      SELECT device, COUNT(*) AS c, AVG(amount_wan) AS a,
             MIN(amount_wan) AS mn, MAX(amount_wan) AS mx,
             MIN(year) AS y0, MAX(year) AS y1
      FROM $_table
      WHERE device != ''
      GROUP BY device
      HAVING c >= ?
      ORDER BY c DESC
      LIMIT ?
    ''', [minSamples, limit]);
    return r
        .map((e) => DeviceSeed(
              device: (e['device'] as String?) ?? '',
              count: (e['c'] as int?) ?? 0,
              avgWan: (e['a'] as num?)?.toDouble(),
              minWan: (e['mn'] as num?)?.toDouble(),
              maxWan: (e['mx'] as num?)?.toDouble(),
              yearMin: e['y0'] as int?,
              yearMax: e['y1'] as int?,
            ))
        .toList();
  }

  /// device → (brand → count)，用于生成画像文档中的品牌分布。
  Future<Map<String, List<MapEntry<String, int>>>> brandDistribution({
    Set<String>? only,
  }) async {
    final d = await db;
    final r = await d.rawQuery('''
      SELECT device, brand, COUNT(*) AS c
      FROM $_table
      WHERE brand != ''
      GROUP BY device, brand
      ORDER BY c DESC
    ''');
    final map = <String, List<MapEntry<String, int>>>{};
    for (final e in r) {
      final device = (e['device'] as String?) ?? '';
      if (device.isEmpty) continue;
      if (only != null && !only.contains(device)) continue;
      final brand = (e['brand'] as String?) ?? '';
      if (brand.isEmpty) continue;
      (map[device] ??= <MapEntry<String, int>>[])
          .add(MapEntry(brand, (e['c'] as int?) ?? 0));
    }
    for (final list in map.values) {
      list.sort((a, b) => b.value.compareTo(a.value));
    }
    return map;
  }

  Future<List<String>> topValues(String column, {int limit = 30}) async {
    const allowed = {'brand', 'device', 'buyer', 'supplier'};
    if (!allowed.contains(column)) return const [];
    final d = await db;
    final r = await d.rawQuery('''
      SELECT $column AS v, COUNT(*) AS c FROM $_table
      WHERE $column != '' GROUP BY $column ORDER BY c DESC LIMIT ?
    ''', [limit]);
    return r.map((e) => (e['v'] as String?) ?? '').where((e) => e.isNotEmpty).toList();
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  static int nextBatchSize(int remaining, {int max = 400}) =>
      math.min(remaining, max);
}
