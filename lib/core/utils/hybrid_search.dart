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
    final qTokens = stemKoreanTokens(query);
    final qBigrams = _hangulBigrams(query);
    if (qTokens.isEmpty && qBigrams.isEmpty) {
      return List<double>.filled(chunks.length, 0);
    }

    final docs = chunks.map((c) => stemKoreanTokens(c.text)).toList();
    final docBigrams = chunks.map((c) => _hangulBigrams(c.text)).toList();
    final scores = List<double>.filled(chunks.length, 0);

    _addBm25Scores(scores, qTokens, docs, weight: 1.0);
    _addBm25Scores(scores, qBigrams, docBigrams, weight: 0.35);
    return scores;
  }

  void _addBm25Scores(
    List<double> scores,
    List<String> qTerms,
    List<List<String>> docs, {
    required double weight,
  }) {
    if (qTerms.isEmpty || docs.isEmpty) return;
    final avgLen = docs.fold<int>(0, (s, d) => s + d.length) / docs.length;
    if (avgLen == 0) return;
    const k1 = 1.5;
    const b = 0.75;

    for (final term in qTerms) {
      final df = docs.where((d) => d.contains(term)).length;
      if (df == 0) continue;
      final idf = math.log((docs.length - df + 0.5) / (df + 0.5) + 1.0);
      for (var i = 0; i < docs.length; i++) {
        final tf = docs[i].where((t) => t == term).length;
        if (tf == 0) continue;
        final denom = tf + k1 * (1 - b + b * (docs[i].length / avgLen));
        scores[i] += weight * idf * (tf * (k1 + 1)) / denom;
      }
    }
  }

  static final RegExp _splitRegex = RegExp(
    r'''[\s,.\-!?/()\[\]{}:;"'`·~<>|+*=]+''',
  );

  static const List<String> _postpositions = [
    '에서부터',
    '에서는',
    '에서도',
    '으로부터',
    '에서',
    '으로',
    '에게',
    '부터',
    '까지',
    '이랑',
    '하고',
    '보다',
    '처럼',
    '에는',
    '에도',
    '은',
    '는',
    '이',
    '가',
    '을',
    '를',
    '의',
    '에',
    '도',
    '만',
    '과',
    '와',
    '로',
  ];

  static const List<String> _locationSuffixes = [
    '역점',
    '지점',
    '본점',
    '호점',
    '동',
    '역',
    '점',
    '구',
    '시',
    '군',
    '읍',
    '면',
  ];

  static final RegExp _hangulOnly = RegExp(r'^[\uAC00-\uD7A3]+$');

  /// Tokenizes [text] and emits raw tokens plus stripped Korean stems.
  static List<String> stemKoreanTokens(String text) {
    final rawTokens = text
        .toLowerCase()
        .split(_splitRegex)
        .where((t) => t.isNotEmpty);
    final out = <String>{};
    for (final raw in rawTokens) {
      out.add(raw);
      var stem = raw;
      for (final pp in _postpositions) {
        if (stem.endsWith(pp) && stem.length - pp.length >= 2) {
          stem = stem.substring(0, stem.length - pp.length);
          out.add(stem);
          break;
        }
      }
      for (final loc in _locationSuffixes) {
        if (stem.endsWith(loc)) {
          final candidate = stem.substring(0, stem.length - loc.length);
          if (candidate.length >= 2 && _hangulOnly.hasMatch(candidate)) {
            out.add(candidate);
            break;
          }
        }
      }
    }
    return out.toList();
  }

  List<String> _hangulBigrams(String text) {
    final tokens = text
        .toLowerCase()
        .split(_splitRegex)
        .where((t) => t.length >= 3);
    final bigrams = <String>[];
    for (final token in tokens) {
      for (var i = 0; i <= token.length - 2; i++) {
        final pair = token.substring(i, i + 2);
        if (_hangulOnly.hasMatch(pair)) {
          bigrams.add(pair);
        }
      }
    }
    return bigrams;
  }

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
