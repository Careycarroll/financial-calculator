import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/market_hypothesis.dart';
import 'diagnostics_log.dart';

/// Persistent local store for immutable [MarketHypothesis] snapshots and
/// separate appendable [HypothesisReview] post-mortem records.
///
/// Mirrors [PortfolioStore] using `SharedPreferences` JSON so it works
/// identically on macOS and Web with zero schema migration risk.
class HypothesisStore extends ChangeNotifier {
  static const _storageKey = 'fc_market_hypotheses_v1';

  HypothesisStore._internal();
  static final HypothesisStore instance = HypothesisStore._internal();

  /// Creates an isolated store instance (useful for unit tests).
  factory HypothesisStore.forTest() => HypothesisStore._internal();

  final List<MarketHypothesis> _hypotheses = [];
  final List<MarketHypothesisDraft> _drafts = [];
  final Map<String, List<HypothesisReview>> _reviewsByHypothesis = {};
  bool _loaded = false;

  List<MarketHypothesis> get hypotheses => List.unmodifiable(_hypotheses);
  List<MarketHypothesisDraft> get drafts => List.unmodifiable(_drafts);
  bool get isLoaded => _loaded;

  List<HypothesisReview> reviewsFor(String hypothesisId) =>
      List.unmodifiable(_reviewsByHypothesis[hypothesisId] ?? const []);

  /// Latest review appended for [hypothesisId], or `null` if unreviewed.
  HypothesisReview? latestReviewFor(String hypothesisId) {
    final list = _reviewsByHypothesis[hypothesisId];
    if (list == null || list.isEmpty) return null;
    return list.last;
  }

  /// All latest reviews across reviewed hypotheses.
  List<HypothesisReview> get latestReviews => [
        for (final h in _hypotheses)
          if (latestReviewFor(h.id) != null) latestReviewFor(h.id)!,
      ];

  HypothesisStatus statusFor(MarketHypothesis h, {DateTime? now}) {
    if ((_reviewsByHypothesis[h.id]?.isNotEmpty ?? false)) {
      return HypothesisStatus.reviewed;
    }
    return h.isDueBy(now ?? DateTime.now())
        ? HypothesisStatus.dueForReview
        : HypothesisStatus.pending;
  }

  List<MarketHypothesis> pending({DateTime? now}) => _hypotheses
      .where((h) => statusFor(h, now: now) == HypothesisStatus.pending)
      .toList();

  List<MarketHypothesis> dueForReview({DateTime? now}) => _hypotheses
      .where((h) => statusFor(h, now: now) == HypothesisStatus.dueForReview)
      .toList();

  List<MarketHypothesis> reviewed() => _hypotheses
      .where((h) => (_reviewsByHypothesis[h.id]?.isNotEmpty ?? false))
      .toList();

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    await reload();
  }

  Future<void> reload() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      _hypotheses.clear();
      _drafts.clear();
      _reviewsByHypothesis.clear();
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        final rawHyps = (decoded['hypotheses'] as List<dynamic>?) ?? const [];
        for (final entry in rawHyps) {
          if (entry is Map) {
            _hypotheses.add(
              MarketHypothesis.fromJson(Map<String, dynamic>.from(entry)),
            );
          }
        }
        final rawDrafts = (decoded['drafts'] as List<dynamic>?) ?? const [];
        for (final entry in rawDrafts) {
          if (entry is Map) {
            try {
              _drafts.add(
                MarketHypothesisDraft.fromJson(
                  Map<String, dynamic>.from(entry),
                ),
              );
            } catch (e) {
              DiagnosticsLog.reportRecoverable(
                'HypothesisStore',
                'Skipped corrupt draft hypothesis entry during load',
                e,
              );
            }
          }
        }
        final rawReviews = (decoded['reviews'] as List<dynamic>?) ?? const [];
        for (final entry in rawReviews) {
          if (entry is Map) {
            final review =
                HypothesisReview.fromJson(Map<String, dynamic>.from(entry));
            if (review.hypothesisId.isNotEmpty) {
              _reviewsByHypothesis
                  .putIfAbsent(review.hypothesisId, () => [])
                  .add(review);
            }
          }
        }
      }
      _loaded = true;
      notifyListeners();
    } catch (e) {
      DiagnosticsLog.instance.log(
        'HypothesisStore',
        'Failed to load hypotheses: $e',
        tag: DiagnosticTag.error,
        isError: true,
      );
      _loaded = true;
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final allReviews = [
        for (final list in _reviewsByHypothesis.values) ...list,
      ];
      final payload = {
        'version': 1,
        'hypotheses': [for (final h in _hypotheses) h.toJson()],
        'reviews': [for (final r in allReviews) r.toJson()],
        if (_drafts.isNotEmpty)
          'drafts': [for (final d in _drafts) d.toJson()],
      };
      await prefs.setString(_storageKey, jsonEncode(payload));
    } catch (e) {
      DiagnosticsLog.instance.log(
        'HypothesisStore',
        'Failed to persist hypotheses: $e',
        tag: DiagnosticTag.error,
        isError: true,
      );
    }
  }

  /// Saves a new immutable hypothesis. Throws [StateError] if [hypothesis.id]
  /// already exists so saved theses cannot be silently overwritten.
  Future<void> addHypothesis(MarketHypothesis hypothesis) async {
    await ensureLoaded();
    if (_hypotheses.any((h) => h.id == hypothesis.id)) {
      throw StateError(
        'Hypothesis "${hypothesis.id}" already exists and is immutable.',
      );
    }
    _hypotheses.add(hypothesis);
    _hypotheses.sort((a, b) => b.asOfDate.compareTo(a.asOfDate));
    notifyListeners();
    await _persist();
  }

  /// Appends a post-mortem [HypothesisReview] linked to an existing thesis
  /// without modifying the original [MarketHypothesis].
  Future<void> appendReview(HypothesisReview review) async {
    await ensureLoaded();
    if (!_hypotheses.any((h) => h.id == review.hypothesisId)) {
      throw StateError(
        'Cannot append review: unknown hypothesis "${review.hypothesisId}".',
      );
    }
    _reviewsByHypothesis
        .putIfAbsent(review.hypothesisId, () => [])
        .add(review);
    notifyListeners();
    await _persist();
  }

  Future<void> deleteHypothesis(String id) async {
    await ensureLoaded();
    final before = _hypotheses.length;
    _hypotheses.removeWhere((h) => h.id == id);
    _reviewsByHypothesis.remove(id);
    if (_hypotheses.length != before) {
      notifyListeners();
      await _persist();
    }
  }

  /// Stages or replaces a reviewable draft without touching immutable logged
  /// hypotheses (#317).
  Future<void> addDraft(MarketHypothesisDraft draft) async {
    await ensureLoaded();
    if (_hypotheses.any((h) => h.id == draft.id)) {
      throw StateError(
        'Draft "${draft.id}" collides with an immutable logged hypothesis.',
      );
    }
    _drafts.removeWhere((d) => d.id == draft.id);
    _drafts.insert(0, draft);
    notifyListeners();
    await _persist();
  }

  Future<void> removeDraft(String id) async {
    await ensureLoaded();
    final before = _drafts.length;
    _drafts.removeWhere((d) => d.id == id);
    if (_drafts.length != before) {
      notifyListeners();
      await _persist();
    }
  }

  /// Promotes a staged draft into an immutable [MarketHypothesis].
  Future<MarketHypothesis?> promoteDraft(String id) async {
    await ensureLoaded();
    final idx = _drafts.indexWhere((d) => d.id == id);
    if (idx < 0) return null;
    final draft = _drafts.removeAt(idx);
    await addHypothesis(draft.hypothesis);
    return draft.hypothesis;
  }
}
