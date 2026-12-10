import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mobile_rag_engine/mobile_rag_engine.dart';

/// 单条检索命中。
class RagHit {
  final String content;
  final double score;
  final Map<String, dynamic> metadata;

  const RagHit({
    required this.content,
    required this.score,
    required this.metadata,
  });

  String get label {
    final type = metadata['type'];
    if (type == 'profile') return '设备画像 · ${metadata['device'] ?? ''}';
    if (type == 'batch') return '本地记录 · 第 ${metadata['batch'] ?? '?'} 批';
    return '本地记录';
  }
}

/// 本地向量索引（mobile_rag_engine）封装。
///
/// 两个 collection：
/// - [recordsCollection]：明细批次（每 8 条记录一个 chunk）
/// - [profilesCollection]：设备品类画像
class RagIndexService {
  static const recordsCollection = 'price_records';
  static const profilesCollection = 'device_profiles';
  static const _modelPackAsset = 'assets/mobile_rag/model-pack.json';

  bool _initialized = false;
  String? _lastError;

  late final _records = MobileRag.instance.inCollection(recordsCollection);
  late final _profiles = MobileRag.instance.inCollection(profilesCollection);

  bool get isInitialized => _initialized;
  String? get lastError => _lastError;

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      await MobileRag.initialize(
        modelPack: const RagModelPack.asset(_modelPackAsset),
        maxChunkChars: 900,
        overlapChars: 60,
        threadLevel: ThreadUseLevel.medium,
        deferIndexWarmup: true,
        defaultVectorWeight: 0.55,
        defaultBm25Weight: 0.45,
      );
      _initialized = true;
      _lastError = null;
    } catch (e, st) {
      _lastError = e.toString();
      debugPrint('RAG 初始化失败: $e\n$st');
      rethrow;
    }
  }

  Future<void> _ensureWarm() async {
    if (!_initialized) await initialize();
    if (!MobileRag.instance.isIndexReady) {
      try {
        await MobileRag.instance.warmupFuture;
      } catch (e) {
        debugPrint('索引预热失败: $e');
      }
    }
  }

  Future<void> addRecordBatch(String text, Map<String, dynamic> meta) async {
    if (!_initialized) await initialize();
    await _records.addDocument(text, metadata: jsonEncode(meta));
  }

  Future<void> addProfile(String text, Map<String, dynamic> meta) async {
    if (!_initialized) await initialize();
    await _profiles.addDocument(text, metadata: jsonEncode(meta));
  }

  Future<void> flush() async {
    if (!_initialized) return;
    try {
      await MobileRag.instance.rebuildIndex();
    } catch (e) {
      debugPrint('rebuildIndex 失败: $e');
    }
  }

  Future<List<RagHit>> searchRecords(
    String query, {
    int topK = 8,
    double? vectorWeight,
    double? bm25Weight,
  }) async {
    await _ensureWarm();
    final chunks = await _records.searchHybrid(
      query,
      topK: topK,
      vectorWeight: vectorWeight,
      bm25Weight: bm25Weight,
    );
    return chunks.map(_toHit).toList();
  }

  Future<List<RagHit>> searchProfiles(
    String query, {
    int topK = 5,
    double? vectorWeight,
    double? bm25Weight,
  }) async {
    await _ensureWarm();
    final chunks = await _profiles.searchHybrid(
      query,
      topK: topK,
      vectorWeight: vectorWeight,
      bm25Weight: bm25Weight,
    );
    return chunks.map(_toHit).toList();
  }

  RagHit _toHit(HybridSearchResult chunk) {
    Map<String, dynamic> meta = const {};
    final raw = chunk.metadata;
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) meta = decoded;
      } catch (_) {}
    }
    return RagHit(
      content: chunk.content,
      score: chunk.score,
      metadata: meta,
    );
  }

  /// 构建期预置向量的命中情况（命中即跳过 ONNX 推理）。
  int get precomputedHits => PrecomputedEmbeddingCache.hits;
  int get precomputedMisses => PrecomputedEmbeddingCache.misses;
  bool get precomputedAvailable => PrecomputedEmbeddingCache.isReady;
  String? get precomputedError => PrecomputedEmbeddingCache.loadError;

  Future<RagStats> stats() async {
    if (!_initialized) return const RagStats(chunks: 0, sources: 0);
    try {
      final s = await MobileRag.instance.getStats();
      return RagStats(
        chunks: s.chunkCount.toInt(),
        sources: s.sourceCount.toInt(),
      );
    } catch (e) {
      debugPrint('读取索引统计失败: $e');
      return const RagStats(chunks: 0, sources: 0);
    }
  }

  Future<void> clear() async {
    if (!_initialized) return;
    try {
      await MobileRag.instance.clearAllData();
    } catch (e) {
      debugPrint('清空索引失败: $e');
      rethrow;
    }
  }
}

class RagStats {
  final int chunks;
  final int sources;

  const RagStats({required this.chunks, required this.sources});
}
