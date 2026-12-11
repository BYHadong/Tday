import 'dart:math' as math;

import '../domain/system_models.dart';

/// Scored search hit returned by [HybridSearchEngine].
class SearchHit {
  const SearchHit({required this.chunk, required this.score});

  final RagChunk chunk;
  final double score;
}

/// Pure-Dart hybrid BM25 + cosine vector Reciprocal Rank Fusion (RRF) engine.
class HybridSearchEngine {
  const HybridSearchEngine({this.rrfK = 60});

  final int rrfK;

  /// Ranks [chunks] by combining lexical BM25 and optional [queryEmbedding] cosine.
  List<SearchHit> search({
    required String query,
    required List<RagChunk> chunks,
    List<double> queryEmbedding = const [],
    int limit = 10,
  }) {
    if (chunks.isEmpty || query.trim().isEmpty) return const [];

    final bm25Scores = _bm25(query, chunks);
    final bm25Order = _sortedIndices(bm25Scores);

    final hasVector = queryEmbedding.isNotEmpty;
    final vecScores = hasVector
        ? chunks.map((c) => _cosine(queryEmbedding, c.embedding)).toList()
        : List<double>.filled(chunks.length, 0);
    final vecOrder = hasVector ? _sortedIndices(vecScores) : const <int>[];

    final rrf = List<double>.filled(chunks.length, 0);
    for (var rank = 0; rank < bm25Order.length; rank++) {
      final idx = bm25Order[rank];
      if (bm25Scores[idx] > 0) {
        rrf[idx] += 1.0 / (rrfK + rank + 1);
      }
    }
    for (var rank = 0; rank < vecOrder.length; rank++) {
      final idx = vecOrder[rank];
      if (vecScores[idx] > 0) {
        rrf[idx] += 1.0 / (rrfK + rank + 1);
      }
    }

    final hits = <SearchHit>[];
    for (var i = 0; i < chunks.length; i++) {
      if (rrf[i] > 0) {
        hits.add(SearchHit(chunk: chunks[i], score: rrf[i]));
      }
    }
    hits.sort((a, b) => b.score.compareTo(a.score));
    return hits.take(limit).toList();
  }

  List<double> _bm25(String query, List<RagChunk> chunks) {
    final qTokens = _tokenize(query);
    if (qTokens.isEmpty) return List<double>.filled(chunks.length, 0);

    final docs = chunks.map((c) => _tokenize(c.text)).toList();
    final avgLen = docs.fold<int>(0, (s, d) => s + d.length) / docs.length;
    const k1 = 1.5;
    const b = 0.75;

    final scores = List<double>.filled(chunks.length, 0);
    for (final term in qTokens) {
      final df = docs.where((d) => d.contains(term)).length;
      if (df == 0) continue;
      final idf = math.log((docs.length - df + 0.5) / (df + 0.5) + 1.0);
      for (var i = 0; i < docs.length; i++) {
        final tf = docs[i].where((t) => t == term).length;
        if (tf == 0) continue;
        final denom = tf + k1 * (1 - b + b * (docs[i].length / avgLen));
        scores[i] += idf * (tf * (k1 + 1)) / denom;
      }
    }
    return scores;
  }

  List<String> _tokenize(String text) => text
      .toLowerCase()
      .split(RegExp(r'[\s,.\-!?/()]+'))
      .where((t) => t.isNotEmpty)
      .toList();

  double _cosine(List<double> a, List<double> b) {
    if (a.isEmpty || b.isEmpty || a.length != b.length) return 0;
    var dot = 0.0;
    var normA = 0.0;
    var normB = 0.0;
    for (var i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      normA += a[i] * a[i];
      normB += b[i] * b[i];
    }
    final denom = math.sqrt(normA) * math.sqrt(normB);
    return denom == 0 ? 0 : dot / denom;
  }

  List<int> _sortedIndices(List<double> scores) {
    final indices = List<int>.generate(scores.length, (i) => i);
    indices.sort((a, b) => scores[b].compareTo(scores[a]));
    return indices;
  }
}
