import 'dart:math' as math;

/// 通用格式化工具：金额、日期、计数。
class Fmt {
  Fmt._();

  /// 金额（万元）→ 人类可读。小于 1 万元时用元表示。
  static String wan(num? v) {
    if (v == null) return '—';
    final d = v.toDouble();
    if (!d.isFinite) return '—';
    if (d == 0) return '0';
    if (d.abs() < 0.1) return '${(d * 10000).round()} 元';
    if (d.abs() >= 10000) return '${(d / 10000).toStringAsFixed(2)} 亿元';
    if (d.abs() >= 1000) return '${d.toStringAsFixed(0)} 万元';
    return '${d.toStringAsFixed(1)} 万元';
  }

  /// 纯数字（不带单位），用于表格。
  static String num2(num? v, {int digits = 1}) {
    if (v == null) return '—';
    final d = v.toDouble();
    if (!d.isFinite) return '—';
    if (d == d.roundToDouble() && d.abs() < 1e15) {
      return d.toStringAsFixed(0);
    }
    return d.toStringAsFixed(digits);
  }

  static String int0(num? v) {
    if (v == null) return '—';
    final d = v.toDouble();
    if (!d.isFinite) return '—';
    return _thousands(d.round());
  }

  static String _thousands(int v) {
    final s = v.abs().toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return '${v < 0 ? '-' : ''}$buf';
  }

  static String date(String? iso) {
    if (iso == null || iso.isEmpty) return '—';
    return iso;
  }

  static String bytes(int? b) {
    if (b == null) return '—';
    if (b < 1024) return '$b B';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
    if (b < 1024 * 1024 * 1024) {
      return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    return '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
  }

  static String duration(Duration d) {
    if (d.inSeconds < 60) return '${d.inSeconds} 秒';
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    if (m < 60) return '$m 分 $s 秒';
    return '${d.inHours} 小时 ${m % 60} 分';
  }

  /// 百分位（0~1 输入）
  static double percentile(List<double> sorted, double p) {
    if (sorted.isEmpty) return 0;
    if (sorted.length == 1) return sorted.first;
    final idx = (sorted.length - 1) * p;
    final lo = idx.floor();
    final hi = idx.ceil();
    if (lo == hi) return sorted[lo];
    final w = idx - lo;
    return sorted[lo] * (1 - w) + sorted[hi] * w;
  }

  static double? median(List<double> values) {
    if (values.isEmpty) return null;
    final s = [...values]..sort();
    return percentile(s, 0.5);
  }

  static String clampText(String s, int max) {
    if (s.length <= max) return s;
    return '${s.substring(0, math.max(0, max - 1))}…';
  }
}
