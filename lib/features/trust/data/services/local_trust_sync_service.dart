import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class LocalTrustSyncService {
  LocalTrustSyncService(this._firestore, this._auth);

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  static const double _successWeight = 0.35;
  static const double _confidenceWeight = 0.25;
  static const double _behaviorWeight = 0.25;
  static const double _maturityWeight = 0.15;
  static const double _neutralBaseline = 50;
  static const int _minActivityActions = 3;
  static const int _minConfidenceSamples = 2;
  static const int _maturityCapDays = 120;
  static const double _reportCreditWeight = 0.5;
  static const String _trustModelVersion = 'v4.0_weighted_reputation_local';

  Future<void> syncUserTrust({
    required String userId,
    required String relatedClaimId,
  }) async {
    final actorId = _auth.currentUser?.uid.trim() ?? '';
    final normalizedUserId = userId.trim();
    final normalizedClaimId = relatedClaimId.trim();
    if (actorId.isEmpty ||
        normalizedUserId.isEmpty ||
        normalizedClaimId.isEmpty) {
      return;
    }

    final userRef = _firestore.collection('users').doc(normalizedUserId);
    final results = await Future.wait([
      userRef.get(),
      _firestore
          .collection('claims')
          .where('claimantId', isEqualTo: normalizedUserId)
          .limit(200)
          .get(),
      _firestore
          .collection('claims')
          .where('finderId', isEqualTo: normalizedUserId)
          .limit(200)
          .get(),
      _firestore
          .collection('claims')
          .where('ownerId', isEqualTo: normalizedUserId)
          .limit(200)
          .get(),
      _firestore
          .collection('items')
          .where('reporterId', isEqualTo: normalizedUserId)
          .limit(200)
          .get(),
      _firestore
          .collection('items')
          .where('userId', isEqualTo: normalizedUserId)
          .limit(200)
          .get(),
    ]);

    final userSnap = results[0] as DocumentSnapshot<Map<String, dynamic>>;
    if (!userSnap.exists) return;

    final userData = userSnap.data() ?? const <String, dynamic>{};
    final claimsAsClaimant = (results[1] as QuerySnapshot<Map<String, dynamic>>)
        .docs
        .map((doc) => doc.data())
        .toList();

    final claimsByRole = <String, Map<String, dynamic>>{};
    for (final snap in [
      results[2] as QuerySnapshot<Map<String, dynamic>>,
      results[3] as QuerySnapshot<Map<String, dynamic>>,
    ]) {
      for (final doc in snap.docs) {
        claimsByRole[doc.id] = doc.data();
      }
    }
    final claimsAsFinder = claimsByRole.values.toList();

    final itemsById = <String, Map<String, dynamic>>{};
    for (final snap in [
      results[4] as QuerySnapshot<Map<String, dynamic>>,
      results[5] as QuerySnapshot<Map<String, dynamic>>,
    ]) {
      for (final doc in snap.docs) {
        itemsById[doc.id] = doc.data();
      }
    }
    final items = itemsById.values.toList();

    final stats = _deriveStats(
      userData: userData,
      claimantClaims: claimsAsClaimant,
      finderClaims: claimsAsFinder,
      items: items,
    );
    final behavior = _computeBehaviorComponent(
      claimantClaims: claimsAsClaimant,
      items: items,
      isSuspicious: userData['suspicious'] == true,
    );
    final maturity = _computeMaturityComponent(userData);
    final success = _computeSuccessComponent(
      successfulReturns: stats.successfulReturns,
      verifiedReports: stats.verifiedReports,
      penalties: stats.penalties,
      failedClaims: stats.failedClaims,
    );
    final confidence = _computeAverageConfidenceComponent(
      confidenceSum: stats.confidenceSum,
      confidenceCount: stats.confidenceCount,
    );
    final score = _trustScoreFromSignals(
      success: success,
      confidence: confidence,
      behavior: behavior.score,
      maturity: maturity,
    );
    final trustTier = _trustTierFromScore(score);

    await userRef.set({
      'trustScore': score,
      'trustTier': trustTier,
      'itemsReturned': stats.successfulReturns,
      'peopleHelped': stats.successfulReturns,
      'stats': {
        'successfulReturns': stats.successfulReturns,
        'verifiedReports': stats.verifiedReports,
        'penalties': stats.penalties,
        'failedClaims': stats.failedClaims,
        'confidenceSum': stats.confidenceSum,
        'confidenceCount': stats.confidenceCount,
      },
      'trustSignals': {
        'successfulReturns': stats.successfulReturns,
        'verifiedReports': stats.verifiedReports,
        'confirmedPenalties': stats.penalties,
        'failedClaims': stats.failedClaims,
        'confidenceSum': stats.confidenceSum,
        'confidenceCount': stats.confidenceCount,
        'lastMeaningfulActionAt': FieldValue.serverTimestamp(),
      },
      'trustModelVersion': _trustModelVersion,
      'trustModelMeta': {
        'weights': {
          'success': _successWeight,
          'confidence': _confidenceWeight,
          'behavior': _behaviorWeight,
          'maturity': _maturityWeight,
        },
        'neutralBaseline': _neutralBaseline,
        'minActivityActions': _minActivityActions,
        'minConfidenceSamples': _minConfidenceSamples,
        'maturityCapDays': _maturityCapDays,
        'tiers': {
          'riskyMax': 29,
          'neutralMax': 59,
          'trustedMax': 79,
        },
        'components': {
          'success': success,
          'confidence': confidence,
          'behavior': behavior.score,
          'maturity': maturity,
        },
        'behaviorWindows': {
          'claimsLast24h': behavior.claimsLast24h,
          'rejectionsLast30d': behavior.rejectionsLast30d,
          'reportsLast30d': behavior.reportsLast30d,
        },
        'recomputedAt': FieldValue.serverTimestamp(),
      },
      'trustLastClaimId': normalizedClaimId,
      'trustLastActorId': actorId,
      'trustLastUpdatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  _DerivedStats _deriveStats({
    required Map<String, dynamic> userData,
    required List<Map<String, dynamic>> claimantClaims,
    required List<Map<String, dynamic>> finderClaims,
    required List<Map<String, dynamic>> items,
  }) {
    final successfulReturns = finderClaims.where((claim) {
      final status = _string(claim['status']).toLowerCase();
      return status == 'completed' || status == 'recovered';
    }).length;

    final verifiedReports = items.where((item) {
      final status = _string(item['status']).toLowerCase();
      if (status == 'deleted') return false;
      return status == 'claimed' ||
          status == 'recovered' ||
          status == 'resolved' ||
          _string(item['activeClaimId']).isNotEmpty;
    }).length;

    final failedClaims = claimantClaims.where((claim) {
      final status = _string(claim['status']).toLowerCase();
      if (status != 'rejected') return false;
      final reason = _string(claim['rejectionReason']).toLowerCase();
      return reason != 'item_claimed_elsewhere' &&
          reason != 'auto_closed_claim_taken';
    }).length;

    final reviewedClaims = claimantClaims.where((claim) {
      final status = _string(claim['status']).toLowerCase();
      return status == 'approved' ||
          status == 'accepted' ||
          status == 'completed' ||
          status == 'rejected';
    }).toList();

    var confidenceSum = 0.0;
    var confidenceCount = 0;
    for (final claim in reviewedClaims) {
      final stored = _doubleValue(claim['confidenceScore']);
      if (stored != null) {
        confidenceSum += stored.clamp(0, 1);
        confidenceCount += 1;
        continue;
      }

      final status = _string(claim['status']).toLowerCase();
      final attempts = _intValue(claim['attempts']);
      final answerCount = _intValue(claim['answerCount']);
      final inferred = _fallbackClaimConfidence(
        approved: status == 'approved' ||
            status == 'accepted' ||
            status == 'completed',
        attempts: attempts,
        answerCount: answerCount,
      );
      confidenceSum += inferred;
      confidenceCount += 1;
    }

    final existingStats =
        (userData['stats'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final existingSignals =
        (userData['trustSignals'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final penalties = max(
      _intValue(existingStats['penalties']),
      _intValue(existingSignals['confirmedPenalties']),
    );

    return _DerivedStats(
      successfulReturns: successfulReturns,
      verifiedReports: verifiedReports,
      penalties: penalties,
      failedClaims: failedClaims,
      confidenceSum: confidenceSum,
      confidenceCount: confidenceCount,
    );
  }

  _BehaviorMetrics _computeBehaviorComponent({
    required List<Map<String, dynamic>> claimantClaims,
    required List<Map<String, dynamic>> items,
    required bool isSuspicious,
  }) {
    final now = DateTime.now();
    final last24h = now.subtract(const Duration(hours: 24));
    final last30d = now.subtract(const Duration(days: 30));

    var claimsLast24h = 0;
    var rejectionsLast30d = 0;

    for (final claim in claimantClaims) {
      final createdAt = _asDateTime(claim['createdAt']);
      if (createdAt != null && !createdAt.isBefore(last24h)) {
        claimsLast24h += 1;
      }

      final status = _string(claim['status']).toLowerCase();
      final rejectionReason = _string(claim['rejectionReason']).toLowerCase();
      final reviewedAt = _asDateTime(claim['reviewedAt']) ??
          _asDateTime(claim['updatedAt']);
      final ignored = rejectionReason == 'item_claimed_elsewhere' ||
          rejectionReason == 'auto_closed_claim_taken';
      if (status == 'rejected' &&
          !ignored &&
          reviewedAt != null &&
          !reviewedAt.isBefore(last30d)) {
        rejectionsLast30d += 1;
      }
    }

    final recentReports = items.where((item) {
      final status = _string(item['status']).toLowerCase();
      final createdAt = _asDateTime(item['createdAt']);
      return status != 'deleted' &&
          createdAt != null &&
          !createdAt.isBefore(last30d);
    }).length;

    final extraClaims = max(0, claimsLast24h - 3);
    final claimPenalty = ((extraClaims / 3) * 30).clamp(0, 30).toDouble();
    final rejectionPenalty =
        ((rejectionsLast30d / 4) * 40).clamp(0, 40).toDouble();
    final reportBonus = ((recentReports / 5) * 15).clamp(0, 15).toDouble();
    final suspiciousPenalty = isSuspicious ? 25.0 : 0.0;
    final score =
        (65 + reportBonus - claimPenalty - rejectionPenalty - suspiciousPenalty)
            .clamp(0, 100)
            .toDouble();

    return _BehaviorMetrics(
      score: score,
      claimsLast24h: claimsLast24h,
      rejectionsLast30d: rejectionsLast30d,
      reportsLast30d: recentReports,
    );
  }

  double _computeMaturityComponent(Map<String, dynamic> userData) {
    final createdAt =
        _asDateTime(userData['createdAt']) ?? _asDateTime(userData['dateJoined']);
    if (createdAt == null) return 0;
    final ageDays =
        DateTime.now().difference(createdAt).inHours.abs().toDouble() / 24.0;
    return ((ageDays / _maturityCapDays) * 100).clamp(0, 100).toDouble();
  }

  double _computeSuccessComponent({
    required int successfulReturns,
    required int verifiedReports,
    required int penalties,
    required int failedClaims,
  }) {
    final positiveActions =
        successfulReturns + (verifiedReports * _reportCreditWeight);
    final evaluatedActions = positiveActions + penalties + failedClaims;
    final rawSuccess =
        evaluatedActions <= 0 ? 0.5 : positiveActions / evaluatedActions;
    return _blendTowardNeutral(
      rawSuccess * 100,
      evaluatedActions,
      _minActivityActions,
    ).clamp(0, 100).toDouble();
  }

  double _computeAverageConfidenceComponent({
    required double confidenceSum,
    required int confidenceCount,
  }) {
    final rawAverage = confidenceCount <= 0
        ? _neutralBaseline
        : ((confidenceSum / confidenceCount) * 100).clamp(0, 100).toDouble();
    return _blendTowardNeutral(
      rawAverage,
      confidenceCount,
      _minConfidenceSamples,
    ).clamp(0, 100).toDouble();
  }

  int _trustScoreFromSignals({
    required double success,
    required double confidence,
    required double behavior,
    required double maturity,
  }) {
    final raw = (_successWeight * success) +
        (_confidenceWeight * confidence) +
        (_behaviorWeight * behavior) +
        (_maturityWeight * maturity);
    return raw.clamp(0, 100).round();
  }

  String _trustTierFromScore(int score) {
    if (score <= 29) return 'risky';
    if (score <= 59) return 'neutral';
    if (score <= 79) return 'trusted';
    return 'highly_trusted';
  }

  double _blendTowardNeutral(
    double rawScore,
    num sampleCount,
    int minSamples,
  ) {
    final factor =
        (sampleCount.toDouble() / max(1, minSamples)).clamp(0, 1).toDouble();
    return (rawScore * factor) + (_neutralBaseline * (1 - factor));
  }

  double _fallbackClaimConfidence({
    required bool approved,
    required int attempts,
    required int answerCount,
  }) {
    final attemptPenalty = max(0, attempts - 1) * 0.06;
    final richnessBoost = (min(answerCount, 3) / 3) * 0.08;
    final base = approved ? 0.78 : 0.22;
    return (base + richnessBoost - attemptPenalty).clamp(0, 1).toDouble();
  }

  DateTime? _asDateTime(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  int _intValue(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse((value ?? '').toString()) ?? 0;
  }

  double? _doubleValue(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse((value ?? '').toString());
  }

  String _string(dynamic value) => (value ?? '').toString().trim();
}

class _DerivedStats {
  const _DerivedStats({
    required this.successfulReturns,
    required this.verifiedReports,
    required this.penalties,
    required this.failedClaims,
    required this.confidenceSum,
    required this.confidenceCount,
  });

  final int successfulReturns;
  final int verifiedReports;
  final int penalties;
  final int failedClaims;
  final double confidenceSum;
  final int confidenceCount;
}

class _BehaviorMetrics {
  const _BehaviorMetrics({
    required this.score,
    required this.claimsLast24h,
    required this.rejectionsLast30d,
    required this.reportsLast30d,
  });

  final double score;
  final int claimsLast24h;
  final int rejectionsLast30d;
  final int reportsLast30d;
}
