import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_rag_engine/services/precomputed_embedding_cache.dart';

/// 校验构建期预置向量与 Dart 侧查表逻辑一致（不依赖真机）。
///
/// 若尚未生成 vectors.bin（未跑工具链），测试自动跳过。
void main() {
  final bin = File('assets/precomputed/vectors.bin');
  final docs = File('build/precomputed/docs.jsonl');

  test('vectors.bin 结构与命中', () {
    if (!bin.existsSync() || !docs.existsSync()) {
      markTestSkipped('尚未生成 assets/precomputed/vectors.bin，跳过');
      return;
    }
    final bytes = bin.readAsBytesSync();
    PrecomputedEmbeddingCache.debugLoad(bytes);

    expect(PrecomputedEmbeddingCache.isReady, isTrue,
        reason: PrecomputedEmbeddingCache.loadError ?? '');
    expect(PrecomputedEmbeddingCache.dim, 512);

    final lines = docs
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .toList(growable: false);
    expect(PrecomputedEmbeddingCache.count, lines.length);

    // 逐条抽样 200 条，命中率必须是 100%（文本与手机端逐字一致）
    var checked = 0;
    for (var i = 0; i < lines.length && checked < 200; i += lines.length ~/ 200) {
      final text = (jsonDecode(lines[i]) as Map)['text'] as String;
      final vec = PrecomputedEmbeddingCache.lookup(text);
      expect(vec, isNotNull, reason: '未命中：${text.substring(0, 40)}');
      expect(vec!.length, 512);
      expect(vec.any((v) => v.abs() > 1e-6), isTrue);
      checked++;
    }
    expect(checked, greaterThan(0));

    // 空白归一化后仍应命中
    final first = (jsonDecode(lines.first) as Map)['text'] as String;
    final spaced = first.split('').join(' ');
    expect(PrecomputedEmbeddingCache.lookup(spaced), isNotNull);

    // 不存在的文本必须未命中（不能误命中别的向量）
    expect(PrecomputedEmbeddingCache.lookup('这句话一定不在数据集里·xyz'), isNull);
  });
}
