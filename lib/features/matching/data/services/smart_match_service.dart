import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

class SmartMatchScoreBreakdown {
  const SmartMatchScoreBreakdown({
    required this.score,
    required this.scorePercent,
    required this.textSimilarity,
    required this.imageSimilarity,
    required this.locationSimilarity,
    required this.timeCloseness,
    required this.colorSimilarity,
    required this.categoryGate,
    required this.sourceLocationZone,
    required this.candidateLocationZone,
  });

  final double score;
  final int scorePercent;
  final double textSimilarity;
  final double imageSimilarity;
  final double locationSimilarity;
  final double timeCloseness;
  final double colorSimilarity;
  final double categoryGate;
  final String sourceLocationZone;
  final String candidateLocationZone;

  Map<String, dynamic> toFirestoreBreakdown() {
    return <String, dynamic>{
      'textSimilarity': textSimilarity,
      'locationSimilarity': locationSimilarity,
      'timeCloseness': timeCloseness,
      'imageSimilarity': imageSimilarity,
      'colorSimilarity': colorSimilarity,
      'categoryGate': categoryGate,
      'sourceLocationZone': sourceLocationZone,
      'candidateLocationZone': candidateLocationZone,
    };
  }
}

class SmartMatchRecord {
  const SmartMatchRecord({
    required this.id,
    required this.sourceItemId,
    required this.candidateItemId,
    required this.sourceOwnerId,
    required this.targetOwnerId,
    required this.matchScore,
    required this.confidenceScore,
    required this.level,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String sourceItemId;
  final String candidateItemId;
  final String sourceOwnerId;
  final String targetOwnerId;
  final int matchScore;
  final double confidenceScore;
  final String level;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isStrong => level == 'strong' || matchScore >= 75;

  factory SmartMatchRecord.fromSnapshot(
    QueryDocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data();
    return SmartMatchRecord(
      id: snapshot.id,
      sourceItemId: _readString(data['sourceItemId']),
      candidateItemId: _readString(data['candidateItemId']),
      sourceOwnerId: _readString(data['sourceOwnerId']),
      targetOwnerId: _readString(data['targetOwnerId']),
      matchScore: _readInt(data['matchScore']),
      confidenceScore: _readDouble(data['confidenceScore']),
      level: _readString(data['level']),
      createdAt: _readDate(data['createdAt']),
      updatedAt: _readDate(data['updatedAt']),
    );
  }
}

class SmartMatchItemSummary {
  const SmartMatchItemSummary({
    required this.itemId,
    required this.bestScore,
    required this.level,
    required this.matchCount,
    required this.mostRecentAt,
  });

  final String itemId;
  final int bestScore;
  final String level;
  final int matchCount;
  final DateTime mostRecentAt;

  bool get isStrong => level == 'strong' || bestScore >= 75;
}

class SmartMatchService {
  static const bool _enableClientMatchFallback = bool.fromEnvironment(
    'ENABLE_CLIENT_MATCH_FALLBACK',
    defaultValue: true,
  );
  static const int _suggestedMatchThreshold = 50;
  static const int _potentialMatchThreshold = 75;
  static const int _maxMatchScan = 180;
  static const String _matchAlgorithmVersion = 'match_v3_zone_weighted';

  final FirebaseFirestore? _firestore;
  final FirebaseAuth? _auth;

  SmartMatchService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore,
      _auth = auth;

  bool get isEnabled => _enableClientMatchFallback;

  static Map<String, SmartMatchItemSummary> buildItemSummaryIndex(
    Iterable<SmartMatchRecord> records,
  ) {
    final summaries = <String, SmartMatchItemSummary>{};

    void absorb({required String itemId, required SmartMatchRecord record}) {
      if (itemId.isEmpty || record.matchScore <= 0) return;
      final current = summaries[itemId];
      if (current == null) {
        summaries[itemId] = SmartMatchItemSummary(
          itemId: itemId,
          bestScore: record.matchScore,
          level: record.level,
          matchCount: 1,
          mostRecentAt: record.updatedAt,
        );
        return;
      }

      final nextBestScore = max(current.bestScore, record.matchScore);
      final nextLevel = nextBestScore >= 75
          ? 'strong'
          : (current.level == 'strong' || record.level == 'strong')
          ? 'strong'
          : 'suggested';
      final nextMostRecentAt = record.updatedAt.isAfter(current.mostRecentAt)
          ? record.updatedAt
          : current.mostRecentAt;

      summaries[itemId] = SmartMatchItemSummary(
        itemId: itemId,
        bestScore: nextBestScore,
        level: nextLevel,
        matchCount: current.matchCount + 1,
        mostRecentAt: nextMostRecentAt,
      );
    }

    for (final record in records) {
      absorb(itemId: record.sourceItemId, record: record);
      absorb(itemId: record.candidateItemId, record: record);
    }

    return summaries;
  }

  @visibleForTesting
  SmartMatchScoreBreakdown computeScorePreview({
    required Map<String, dynamic> source,
    required Map<String, dynamic> candidate,
  }) {
    return _computePotentialMatchScore(source: source, candidate: candidate);
  }

  Future<void> runMatchingForItem({
    required String itemId,
    required Map<String, dynamic> itemData,
    String? currentUserId,
  }) async {
    if (!_enableClientMatchFallback) return;

    final sourceType = _s(itemData['type']).toLowerCase();
    if (sourceType != 'lost' && sourceType != 'found') return;

    final firestore = _firestore ?? FirebaseFirestore.instance;

    final sourceOwnerId = _itemOwnerId(
      itemData,
      fallback:
          currentUserId ??
          _auth?.currentUser?.uid ??
          FirebaseAuth.instance.currentUser?.uid ??
          '',
    );
    if (sourceOwnerId.isEmpty) return;

    final candidateType = sourceType == 'lost' ? 'found' : 'lost';
    final sourceCategory = _resolvedCategory(itemData);
    if (sourceCategory.isEmpty) return;

    final cutoff = Timestamp.fromDate(
      DateTime.now().subtract(const Duration(days: 30)),
    );
    final candidates = await firestore
        .collection('items')
        .where('type', isEqualTo: candidateType)
        .where('createdAt', isGreaterThanOrEqualTo: cutoff)
        .limit(_maxMatchScan)
        .get();

    final batch = firestore.batch();
    var writes = 0;

    for (final doc in candidates.docs) {
      if (doc.id == itemId) continue;

      final candidate = doc.data();
      final candidateStatus = _s(candidate['status']).toLowerCase();
      if (!(candidateStatus == 'open' ||
          candidateStatus == 'available' ||
          candidateStatus == 'matched')) {
        continue;
      }

      final candidateOwnerId = _itemOwnerId(candidate);
      if (candidateOwnerId.isEmpty || candidateOwnerId == sourceOwnerId) {
        continue;
      }

      final candidateCategory = _resolvedCategory(candidate);
      if (candidateCategory.isEmpty || candidateCategory != sourceCategory) {
        continue;
      }

      if (!_withinRadiusCandidate(itemData, candidate)) continue;

      final score = _computePotentialMatchScore(
        source: itemData,
        candidate: candidate,
      );
      final rawScore = score.score;
      final scorePercent = score.scorePercent;
      if (scorePercent < _suggestedMatchThreshold) continue;

      final pairKey = _pairKey(itemId, doc.id);
      final level = scorePercent >= _potentialMatchThreshold
          ? 'strong'
          : 'suggested';
      final commonPayload = <String, dynamic>{
        'matchId': pairKey,
        'pairKey': pairKey,
        'sourceItemId': itemId,
        'candidateItemId': doc.id,
        'sourceItemType': sourceType,
        'candidateItemType': candidateType,
        'sourceTitle': _itemTitle(itemData),
        'candidateTitle': _itemTitle(candidate),
        'sourceCategory': sourceCategory,
        'candidateCategory': candidateCategory,
        'confidenceScore': rawScore,
        'matchScore': scorePercent,
        'scoreBreakdown': score.toFirestoreBreakdown(),
        'algorithmVersion': _matchAlgorithmVersion,
        'createdBy': sourceOwnerId,
        'sourceOwnerId': sourceOwnerId,
        'targetOwnerId': candidateOwnerId,
        'level': level,
        'shouldNotify': scorePercent >= _potentialMatchThreshold,
        'status': level,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

      final matchRef = firestore.collection('matches').doc(pairKey);
      batch.set(matchRef, commonPayload, SetOptions(merge: true));
      writes += 1;

      if (scorePercent < _potentialMatchThreshold) {
        if (writes >= 450) break;
        continue;
      }

      final sourceAlertRef = firestore
          .collection('matchAlerts')
          .doc('${pairKey}_$sourceOwnerId');
      final candidateAlertRef = firestore
          .collection('matchAlerts')
          .doc('${pairKey}_$candidateOwnerId');

      batch.set(sourceAlertRef, {
        ...commonPayload,
        'alertId': sourceAlertRef.id,
        'userId': sourceOwnerId,
        'otherUserId': candidateOwnerId,
        'status': 'unread',
        'alertLevel': level,
        'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      batch.set(candidateAlertRef, {
        ...commonPayload,
        'alertId': candidateAlertRef.id,
        'userId': candidateOwnerId,
        'otherUserId': sourceOwnerId,
        'status': 'unread',
        'alertLevel': level,
        'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      writes += 2;
      if (writes >= 450) break;
    }

    if (writes > 0) {
      await batch.commit();
    }
  }

  Future<void> runMatchingForFoundItem({
    required Map<String, dynamic> foundItem,
    required String foundItemId,
    String? currentUserId,
  }) {
    return runMatchingForItem(
      itemId: foundItemId,
      itemData: <String, dynamic>{
        ...foundItem,
        'type': foundItem['type'] ?? 'found',
      },
      currentUserId: currentUserId,
    );
  }

  Future<void> runMatchingForLostItem({
    required Map<String, dynamic> lostItem,
    required String lostItemId,
    String? currentUserId,
  }) {
    return runMatchingForItem(
      itemId: lostItemId,
      itemData: <String, dynamic>{
        ...lostItem,
        'type': lostItem['type'] ?? 'lost',
      },
      currentUserId: currentUserId,
    );
  }

  String normalizeCategory(String category) {
    final raw = category.toLowerCase().trim();
    if (raw.isEmpty) return raw;
    if (raw.contains('electronic') ||
        raw.contains('phone') ||
        raw.contains('laptop') ||
        raw.contains('usb')) {
      return 'electronics';
    }
    if (raw.contains('wallet') || raw.contains('id')) return 'ids_wallets';
    if (raw.contains('key')) return 'keys';
    if (raw.contains('bag') || raw.contains('backpack')) return 'bags';
    return raw;
  }

  Map<String, String> locationMetaFromLabel(String label) {
    final normalized = _normalizeLocationValue(label);
    final buildingId = _detectBuildingId(normalized);
    final subAreaId = _extractSubAreaId(normalized);
    final zoneId = buildingId.isNotEmpty
        ? buildingId
        : _deriveZoneId(normalized);
    return <String, String>{
      'exactId': normalized,
      'buildingId': buildingId,
      'zoneId': zoneId,
      'subAreaId': subAreaId,
    };
  }

  SmartMatchScoreBreakdown _computePotentialMatchScore({
    required Map<String, dynamic> source,
    required Map<String, dynamic> candidate,
  }) {
    final sourceLocation = _locationMeta(source);
    final candidateLocation = _locationMeta(candidate);
    final sourceCategory = _resolvedCategory(source);
    final candidateCategory = _resolvedCategory(candidate);
    if (sourceCategory.isEmpty ||
        candidateCategory.isEmpty ||
        sourceCategory != candidateCategory) {
      return SmartMatchScoreBreakdown(
        score: 0.0,
        scorePercent: 0,
        textSimilarity: 0.0,
        imageSimilarity: 0.0,
        locationSimilarity: 0.0,
        timeCloseness: 0.0,
        colorSimilarity: 0.0,
        categoryGate: 0.0,
        sourceLocationZone: sourceLocation['zoneId'] ?? '',
        candidateLocationZone: candidateLocation['zoneId'] ?? '',
      );
    }

    final text = _keywordScore(source, candidate);
    final image = _imageLabelScore(source, candidate);
    final location = _locationScore(source, candidate);
    final time = _timeScore(source, candidate);
    final color = _colorScore(source, candidate);

    var weightedScore = 0.0;
    var weightTotal = 0.0;

    void addSignal({
      required double value,
      required double weight,
      required bool active,
    }) {
      if (!active) return;
      weightedScore += value * weight;
      weightTotal += weight;
    }

    addSignal(
      value: text,
      weight: 0.38,
      active: _hasKeywordSignal(source) && _hasKeywordSignal(candidate),
    );
    addSignal(
      value: location,
      weight: 0.24,
      active: _hasLocationSignal(source) && _hasLocationSignal(candidate),
    );
    addSignal(
      value: time,
      weight: 0.16,
      active:
          _toDate(source['createdAt']) != null &&
          _toDate(candidate['createdAt']) != null,
    );
    addSignal(
      value: image,
      weight: 0.14,
      active: _hasImageLabelSignal(source) && _hasImageLabelSignal(candidate),
    );
    addSignal(
      value: color,
      weight: 0.08,
      active:
          _extractColorTags(source).isNotEmpty &&
          _extractColorTags(candidate).isNotEmpty,
    );

    var clamped = (weightTotal <= 0 ? 0.0 : weightedScore / weightTotal)
        .clamp(0, 1)
        .toDouble();
    if (text < 0.08 && image < 0.05 && color <= 0 && location <= 0.2) {
      clamped = (clamped * 0.35).clamp(0, 1).toDouble();
    }
    if (_isGenericItem(source) || _isGenericItem(candidate)) {
      clamped = (clamped * 0.92).clamp(0, 1).toDouble();
    }

    return SmartMatchScoreBreakdown(
      score: clamped,
      scorePercent: (clamped * 100).round(),
      textSimilarity: text,
      imageSimilarity: image,
      locationSimilarity: location,
      timeCloseness: time,
      colorSimilarity: color,
      categoryGate: 1.0,
      sourceLocationZone: sourceLocation['zoneId'] ?? '',
      candidateLocationZone: candidateLocation['zoneId'] ?? '',
    );
  }

  double _keywordScore(
    Map<String, dynamic> source,
    Map<String, dynamic> candidate,
  ) {
    final sourceText =
        '${_itemTitle(source)} ${_s(source['category'])} ${_s(source['description'])}';
    final candidateText =
        '${_itemTitle(candidate)} ${_s(candidate['category'])} ${_s(candidate['description'])}';
    final a = _tokenize(sourceText);
    final b = _tokenize(candidateText);
    if (a.isEmpty || b.isEmpty) return 0;
    return _jaccard(a, b);
  }

  double _imageLabelScore(
    Map<String, dynamic> source,
    Map<String, dynamic> candidate,
  ) {
    final sourceRaw =
        (source['imageLabels'] ??
                source['mlLabels'] ??
                source['labels'] ??
                const <dynamic>[])
            as dynamic;
    final candidateRaw =
        (candidate['imageLabels'] ??
                candidate['mlLabels'] ??
                candidate['labels'] ??
                const <dynamic>[])
            as dynamic;
    final sourceLabels = sourceRaw is List
        ? sourceRaw
              .map((e) => _s(e).toLowerCase())
              .where((e) => e.length > 1)
              .toSet()
        : <String>{};
    final candidateLabels = candidateRaw is List
        ? candidateRaw
              .map((e) => _s(e).toLowerCase())
              .where((e) => e.length > 1)
              .toSet()
        : <String>{};
    return _jaccard(sourceLabels, candidateLabels);
  }

  double _colorScore(
    Map<String, dynamic> source,
    Map<String, dynamic> candidate,
  ) {
    final sourceColors = _extractColorTags(source);
    final candidateColors = _extractColorTags(candidate);
    if (sourceColors.isEmpty || candidateColors.isEmpty) return 0;
    if (sourceColors.intersection(candidateColors).isNotEmpty) return 1.0;
    if (_shareColorFamily(sourceColors, candidateColors)) return 0.55;
    return 0;
  }

  double _locationScore(
    Map<String, dynamic> source,
    Map<String, dynamic> candidate,
  ) {
    final sourceLocation = _locationMeta(source);
    final candidateLocation = _locationMeta(candidate);

    if (sourceLocation['exactId']!.isNotEmpty &&
        sourceLocation['exactId'] == candidateLocation['exactId']) {
      return 1.0;
    }

    final sourceBuilding = sourceLocation['buildingId'] ?? '';
    final candidateBuilding = candidateLocation['buildingId'] ?? '';
    final sourceSubArea = sourceLocation['subAreaId'] ?? '';
    final candidateSubArea = candidateLocation['subAreaId'] ?? '';

    if (sourceBuilding.isNotEmpty && candidateBuilding.isNotEmpty) {
      if (sourceBuilding == candidateBuilding &&
          sourceSubArea.isNotEmpty &&
          sourceSubArea == candidateSubArea) {
        return 1.0;
      }
      if (sourceBuilding == candidateBuilding) return 0.8;
      if (_areAdjacentBuildings(sourceBuilding, candidateBuilding)) return 0.5;
      return 0.2;
    }

    final sourceZone = sourceLocation['zoneId'] ?? '';
    final candidateZone = candidateLocation['zoneId'] ?? '';
    if (sourceZone.isNotEmpty && sourceZone == candidateZone) return 0.8;

    final coordScore = _locationScoreFromCoordinates(source, candidate);
    if (coordScore > 0) return coordScore;

    final a = _tokenize(sourceLocation['raw'] ?? '');
    final b = _tokenize(candidateLocation['raw'] ?? '');
    if (a.isEmpty || b.isEmpty) return 0.2;
    final overlap = _jaccard(a, b);
    if (overlap >= 0.65) return 0.8;
    if (overlap >= 0.30) return 0.5;
    return 0.2;
  }

  double _timeScore(
    Map<String, dynamic> source,
    Map<String, dynamic> candidate,
  ) {
    final a = _toDate(source['createdAt']);
    final b = _toDate(candidate['createdAt']);
    if (a == null || b == null) return 0.35;

    final diffDays = a.difference(b).inHours.abs() / 24.0;
    var score = exp(-0.22 * diffDays);

    final sourceType = _s(source['type']).toLowerCase();
    final candidateType = _s(candidate['type']).toLowerCase();
    final lostDate = sourceType == 'lost'
        ? a
        : candidateType == 'lost'
        ? b
        : null;
    final foundDate = sourceType == 'found'
        ? a
        : candidateType == 'found'
        ? b
        : null;

    if (lostDate != null && foundDate != null && foundDate.isBefore(lostDate)) {
      final outOfOrderDays =
          lostDate.difference(foundDate).inHours.abs() / 24.0;
      score *= exp(-0.35 * outOfOrderDays);
    }

    return score.clamp(0.05, 1.0).toDouble();
  }

  bool _withinRadiusCandidate(
    Map<String, dynamic> source,
    Map<String, dynamic> candidate,
  ) {
    final sourceLat = _toDouble(source['lat']);
    final sourceLng = _toDouble(source['lng']);
    final candidateLat = _toDouble(candidate['lat']);
    final candidateLng = _toDouble(candidate['lng']);
    if (sourceLat == null ||
        sourceLng == null ||
        candidateLat == null ||
        candidateLng == null) {
      return true;
    }
    final meters = _distanceMeters(
      sourceLat,
      sourceLng,
      candidateLat,
      candidateLng,
    );
    return meters <= 5000;
  }

  double _locationScoreFromCoordinates(
    Map<String, dynamic> source,
    Map<String, dynamic> candidate,
  ) {
    final sourceLat = _toDouble(source['lat']);
    final sourceLng = _toDouble(source['lng']);
    final candidateLat = _toDouble(candidate['lat']);
    final candidateLng = _toDouble(candidate['lng']);
    if (sourceLat == null ||
        sourceLng == null ||
        candidateLat == null ||
        candidateLng == null) {
      return 0;
    }
    final meters = _distanceMeters(
      sourceLat,
      sourceLng,
      candidateLat,
      candidateLng,
    );
    if (meters <= 200) return 1.0;
    if (meters <= 500) return 0.8;
    if (meters <= 1000) return 0.5;
    if (meters <= 5000) return 0.2;
    return 0;
  }

  double _jaccard(Set<String> a, Set<String> b) {
    if (a.isEmpty || b.isEmpty) return 0;
    var overlap = 0;
    for (final token in a) {
      if (b.contains(token)) overlap += 1;
    }
    final union = a.length + b.length - overlap;
    if (union <= 0) return 0;
    return overlap / union;
  }

  Set<String> _tokenize(String text) {
    final cleaned = text
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return <String>{};
    return cleaned
        .split(' ')
        .map((token) => token.trim())
        .where((token) => token.length > 1)
        .toSet();
  }

  bool _hasKeywordSignal(Map<String, dynamic> item) {
    return _tokenize(
      '${_itemTitle(item)} ${_s(item['description'])}',
    ).isNotEmpty;
  }

  bool _hasImageLabelSignal(Map<String, dynamic> item) {
    final raw =
        (item['imageLabels'] ?? item['mlLabels'] ?? item['labels']) as dynamic;
    return raw is List &&
        raw.map((e) => _s(e)).where((e) => e.length > 1).isNotEmpty;
  }

  bool _hasLocationSignal(Map<String, dynamic> item) {
    final meta = _locationMeta(item);
    return (meta['raw'] ?? '').isNotEmpty ||
        (_toDouble(item['lat']) != null && _toDouble(item['lng']) != null);
  }

  bool _isGenericItem(Map<String, dynamic> item) {
    final title = _itemTitle(item).toLowerCase();
    return title.isEmpty ||
        title == 'item' ||
        title == 'other' ||
        title == normalizeCategory(_s(item['category']));
  }

  Set<String> _extractColorTags(Map<String, dynamic> item) {
    final explicitColor = _s(item['color']).toLowerCase();
    final labelTokens = _tokenize(
      [
        _itemTitle(item),
        _s(item['description']),
        _s(item['category']),
        (_s(item['imageLabels']) + _s(item['mlLabels']) + _s(item['labels'])),
        explicitColor,
      ].join(' '),
    );

    const palette = <String, Set<String>>{
      'black': {'black', 'dark', 'charcoal'},
      'white': {'white', 'cream', 'ivory'},
      'blue': {'blue', 'navy', 'azure', 'cyan'},
      'red': {'red', 'maroon', 'crimson', 'burgundy'},
      'green': {'green', 'olive', 'lime'},
      'yellow': {'yellow', 'gold', 'golden'},
      'brown': {'brown', 'tan', 'beige'},
      'gray': {'gray', 'grey', 'silver'},
      'pink': {'pink', 'rose'},
      'purple': {'purple', 'violet'},
      'orange': {'orange', 'amber'},
    };

    final colors = <String>{};
    for (final entry in palette.entries) {
      if (labelTokens.any(entry.value.contains)) {
        colors.add(entry.key);
      }
    }
    return colors;
  }

  bool _shareColorFamily(Set<String> source, Set<String> candidate) {
    const families = <Set<String>>[
      {'black', 'gray', 'white'},
      {'blue', 'purple'},
      {'red', 'pink', 'orange'},
      {'brown', 'yellow'},
    ];
    for (final family in families) {
      if (source.any(family.contains) && candidate.any(family.contains)) {
        return true;
      }
    }
    return false;
  }

  Map<String, String> _locationMeta(Map<String, dynamic> item) {
    final raw = '${_s(item['publicLocationName'])} ${_s(item['locationLabel'])}'
        .trim();
    final derived = locationMetaFromLabel(raw);
    final buildingId = _s(item['locationBuildingId']);
    final zoneId = _s(item['locationZoneId']);
    return <String, String>{
      'raw': raw,
      'exactId': derived['exactId'] ?? '',
      'buildingId': buildingId.isEmpty
          ? (derived['buildingId'] ?? '')
          : buildingId,
      'zoneId': zoneId.isEmpty ? (derived['zoneId'] ?? '') : zoneId,
      'subAreaId': derived['subAreaId'] ?? '',
    };
  }

  String _normalizeLocationValue(String value) {
    return value
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  String _detectBuildingId(String normalized) {
    if (normalized.isEmpty) return '';
    const aliases = <String, List<String>>{
      'library': ['library'],
      'engineering': ['engineering', 'eng block', 'engineer'],
      'student_union': ['student union', 'student center', 'union'],
      'security_office': ['security office', 'security desk'],
      'admin_block': ['admin block', 'administration', 'admin office'],
      'cafeteria': ['cafeteria', 'canteen', 'dining'],
      'main_gate': ['main gate'],
      'vc_square': ['vc square'],
      'hostels': ['hostel', 'dorm', 'residence'],
    };
    for (final entry in aliases.entries) {
      for (final alias in entry.value) {
        if (normalized.contains(alias)) return entry.key;
      }
    }
    return '';
  }

  String _extractSubAreaId(String normalized) {
    if (normalized.isEmpty) return '';
    final patterns = <RegExp>[
      RegExp(r'\b\d+(?:st|nd|rd|th)? floor\b'),
      RegExp(r'\b(room|rm|block|gate|desk)\s*[a-z0-9]+\b'),
    ];
    for (final pattern in patterns) {
      final match = pattern.firstMatch(normalized);
      if (match != null) return match.group(0) ?? '';
    }
    return '';
  }

  String _deriveZoneId(String normalized) {
    if (normalized.isEmpty) return '';
    final tokens = normalized
        .split(' ')
        .where((token) => token.length > 2)
        .take(2)
        .toList();
    return tokens.join('_');
  }

  bool _areAdjacentBuildings(String first, String second) {
    if (first.isEmpty || second.isEmpty) return false;
    const adjacency = <String, Set<String>>{
      'library': {'student_union', 'admin_block', 'security_office'},
      'engineering': {'student_union', 'cafeteria'},
      'student_union': {
        'library',
        'engineering',
        'cafeteria',
        'admin_block',
        'security_office',
      },
      'security_office': {
        'library',
        'student_union',
        'main_gate',
        'admin_block',
      },
      'admin_block': {
        'library',
        'student_union',
        'security_office',
        'main_gate',
      },
      'cafeteria': {'engineering', 'student_union'},
      'main_gate': {'security_office', 'admin_block'},
    };
    return adjacency[first]?.contains(second) == true ||
        adjacency[second]?.contains(first) == true;
  }

  String _resolvedCategory(Map<String, dynamic> item) {
    final categoryKey = _s(item['categoryKey']);
    return categoryKey.isEmpty
        ? normalizeCategory(_s(item['category']))
        : categoryKey;
  }

  String _itemTitle(Map<String, dynamic> item) {
    final title = _s(item['title']);
    if (title.isNotEmpty) return title;
    final category = _s(item['category']);
    return category.isEmpty ? 'Item' : category;
  }

  String _itemOwnerId(Map<String, dynamic> item, {String fallback = ''}) {
    final reporter = _s(item['reporterId']);
    if (reporter.isNotEmpty) return reporter;
    final userId = _s(item['userId']);
    if (userId.isNotEmpty) return userId;
    return fallback;
  }

  DateTime? _toDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  double? _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(_s(value));
  }

  double _distanceMeters(double lat1, double lng1, double lat2, double lng2) {
    const earthRadius = 6371000.0;
    final dLat = _degToRad(lat2 - lat1);
    final dLng = _degToRad(lng2 - lng1);
    final a =
        sin(dLat / 2) * sin(dLat / 2) +
        cos(_degToRad(lat1)) *
            cos(_degToRad(lat2)) *
            sin(dLng / 2) *
            sin(dLng / 2);
    final c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return earthRadius * c;
  }

  double _degToRad(double degree) => degree * (pi / 180.0);

  String _pairKey(String a, String b) {
    final pair = [a.trim(), b.trim()]..sort();
    return '${pair[0]}_${pair[1]}';
  }

  String _s(dynamic value) => (value ?? '').toString().trim();
}

String _readString(dynamic value) => (value ?? '').toString().trim();

int _readInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(_readString(value)) ?? 0;
}

double _readDouble(dynamic value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return double.tryParse(_readString(value)) ?? 0.0;
}

DateTime _readDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) {
    return DateTime.tryParse(value) ?? DateTime.fromMillisecondsSinceEpoch(0);
  }
  return DateTime.fromMillisecondsSinceEpoch(0);
}
