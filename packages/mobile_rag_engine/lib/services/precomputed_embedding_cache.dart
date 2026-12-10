// 构建期预计算向量缓存（本仓库补丁，非上游代码）。
//
// 目的：把「设备中标记录」的向量在构建机上一次算好，随 APK 下发，手机上
// 导入时直接查表命中，跳过 ONNX 推理，导入耗时从数十分钟降到分钟级。
//
// 数据格式（小端）：
//   magic   8B  "MPRVEC01"
//   dim     u32 向量维度
//   count   u32 记录数
//   记录 × count：
//     key   16B  sha256(归一化文本) 前 16 字节
//     scale f32  int8 量化系数
//     vec   dim × i8
//
// 归一化：去掉所有空白字符（含全角空格 \u3000），并剥离引擎可能加上的
// "Header Path: xxx\n" 前缀。构建脚本 tools/build_precomputed_vectors.py
// 使用完全相同的规则。
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show rootBundle;

class PrecomputedEmbeddingCache {
  PrecomputedEmbeddingCache._();

  static const String assetPath = 'assets/precomputed/vectors.bin';
  static const String _magic = 'MPRVEC01';
  static const int _headerBytes = 16;

  static Uint8List? _bytes;
  static ByteData? _data;
  static int _dim = 0;
  static int _count = 0;
  static final Map<int, int> _index = <int, int>{};

  static bool _loaded = false;
  static bool _loading = false;

  /// 命中/未命中计数，供界面展示缓存是否起作用。
  static int hits = 0;
  static int misses = 0;
  static String? loadError;

  static bool get isReady => _loaded && _count > 0;
  static int get dim => _dim;
  static int get count => _count;

  /// 归一化：与构建脚本保持完全一致。
  static String normalize(String text) {
    var t = text;
    if (t.startsWith('Header Path: ')) {
      final nl = t.indexOf('\n');
      if (nl > 0) t = t.substring(nl + 1);
    }
    return t.replaceAll(RegExp(r'[ \t\n\r\f\v\u3000]+'), '');
  }

  /// 惰性加载；资源不存在时静默降级（回落到 ONNX 推理）。
  static Future<void> ensureLoaded() async {
    if (_loaded || _loading) return;
    _loading = true;
    try {
      final raw = await rootBundle.load(assetPath);
      final bytes = raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes);
      _parse(bytes);
    } catch (e) {
      loadError = e.toString();
      _loaded = false;
    } finally {
      _loading = false;
    }
  }

  static void _parse(Uint8List bytes) {
    if (bytes.length < _headerBytes) {
      loadError = '缓存文件过短';
      return;
    }
    final magic = String.fromCharCodes(bytes.sublist(0, 8));
    if (magic != _magic) {
      loadError = '缓存文件标识不匹配：$magic';
      return;
    }
    final bd = ByteData.sublistView(bytes);
    final dim = bd.getUint32(8, Endian.little);
    final count = bd.getUint32(12, Endian.little);
    final recordBytes = 16 + 4 + dim;
    if (dim <= 0 ||
        count <= 0 ||
        bytes.length < _headerBytes + recordBytes * count) {
      loadError = '缓存文件长度与头部不一致';
      return;
    }
    _index.clear();
    var off = _headerBytes;
    for (var i = 0; i < count; i++) {
      final k0 = bd.getUint64(off, Endian.little);
      _index[k0] = off;
      off += recordBytes;
    }
    _bytes = bytes;
    _data = bd;
    _dim = dim;
    _count = count;
    _loaded = true;
    loadError = null;
  }

  /// 查询文本对应的预置向量；未命中返回 null。
  static Float32List? lookup(String text) {
    if (!isReady) {
      misses++;
      return null;
    }
    final norm = normalize(text);
    if (norm.isEmpty) {
      misses++;
      return null;
    }
    final digest = sha256.convert(utf8.encode(norm)).bytes;
    final bd = _data!;
    final k0 = _key64(digest, 0);
    final off = _index[k0];
    if (off == null) {
      misses++;
      return null;
    }
    // 校验后 8 字节，避免 64 位前缀碰撞导致取错向量。
    if (_key64(digest, 8) != bd.getUint64(off + 8, Endian.little)) {
      misses++;
      return null;
    }
    final scale = bd.getFloat32(off + 16, Endian.little);
    final base = off + 20;
    final out = Float32List(_dim);
    for (var i = 0; i < _dim; i++) {
      out[i] = bd.getInt8(base + i) * scale;
    }
    hits++;
    return out;
  }

  static int _key64(List<int> bytes, int start) {
    var v = 0;
    for (var i = 7; i >= 0; i--) {
      v = (v << 8) | bytes[start + i];
    }
    return v;
  }

  static void resetStats() {
    hits = 0;
    misses = 0;
  }

  /// 仅测试用：直接注入字节。
  static void debugLoad(Uint8List bytes) {
    _parse(bytes);
  }

  static Uint8List? get debugBytes => _bytes;
}
