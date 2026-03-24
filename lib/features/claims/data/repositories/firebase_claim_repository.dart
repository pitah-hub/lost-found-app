import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:find_it/features/claims/domain/models/claim_record.dart';
import 'package:find_it/features/claims/domain/models/claim_result.dart';
import 'package:find_it/features/claims/domain/repositories/claim_repository.dart';
import 'package:find_it/features/trust/data/services/local_trust_sync_service.dart';

class FirebaseClaimRepository implements ClaimRepository {
  FirebaseClaimRepository(this._firestore, this._auth)
    : _trustSyncService = LocalTrustSyncService(_firestore, _auth);

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  final LocalTrustSyncService _trustSyncService;

  @override
  Future<ClaimResult> createClaim({
    required String itemId,
    required List<String> answers,
  }) async {
    return _createClaimClientSide(itemId: itemId, answers: answers);
  }

  @override
  Future<ClaimResult> acceptClaim(String claimId) async {
    return _approveClaimClientSide(claimId);
  }

  @override
  Future<ClaimResult> rejectClaim(String claimId) async {
    return _rejectClaimClientSide(claimId);
  }

  @override
  Future<ClaimResult> completeClaim(String claimId) async {
    return confirmReturn(claimId);
  }

  @override
  Future<ClaimResult> confirmReturn(String claimId) async {
    return _markClaimRecoveredClientSide(claimId);
  }

  @override
  Stream<List<ClaimRecord>> watchUserClaims() {
    final uid = _auth.currentUser?.uid;
    if ((uid ?? '').trim().isEmpty) return Stream.value(const <ClaimRecord>[]);

    final controller = StreamController<List<ClaimRecord>>();
    List<ClaimRecord> asOwner = const <ClaimRecord>[];
    List<ClaimRecord> asFinderLegacy = const <ClaimRecord>[];
    List<ClaimRecord> asClaimant = const <ClaimRecord>[];

    void emit() {
      final map = <String, ClaimRecord>{};
      for (final row in [...asOwner, ...asFinderLegacy, ...asClaimant]) {
        map[row.id] = row;
      }
      final rows = map.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      if (!controller.isClosed) controller.add(rows);
    }

    final ownerSub = _firestore
        .collection('claims')
        .where('ownerId', isEqualTo: uid)
        .snapshots()
        .listen((snapshot) {
          asOwner = snapshot.docs
              .map((doc) => _toRecord(doc.id, doc.data()))
              .toList();
          emit();
        }, onError: controller.addError);

    final finderSub = _firestore
        .collection('claims')
        .where('finderId', isEqualTo: uid)
        .snapshots()
        .listen((snapshot) {
          asFinderLegacy = snapshot.docs
              .map((doc) => _toRecord(doc.id, doc.data()))
              .toList();
          emit();
        }, onError: controller.addError);

    final claimantSub = _firestore
        .collection('claims')
        .where('claimantId', isEqualTo: uid)
        .snapshots()
        .listen((snapshot) {
          asClaimant = snapshot.docs
              .map((doc) => _toRecord(doc.id, doc.data()))
              .toList();
          emit();
        }, onError: controller.addError);

    controller.onCancel = () async {
      await ownerSub.cancel();
      await finderSub.cancel();
      await claimantSub.cancel();
    };

    return controller.stream;
  }

  @override
  Stream<List<ClaimRecord>> watchClaimsForItem(String itemId) {
    return _firestore
        .collection('claims')
        .where('itemId', isEqualTo: itemId.trim())
        .snapshots()
        .map((snapshot) {
          final rows =
              snapshot.docs.map((doc) => _toRecord(doc.id, doc.data())).toList()
                ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return rows;
        });
  }

  ClaimRecord _toRecord(String id, Map<String, dynamic> data) {
    return ClaimRecord(
      id: _s(data['claimId']).isEmpty ? id : _s(data['claimId']),
      itemId: _s(data['itemId']),
      claimantId: _s(data['claimantId']),
      ownerId: _s(data['ownerId']).isEmpty
          ? _s(data['finderId'])
          : _s(data['ownerId']),
      status: _statusFromString(_s(data['status']).toLowerCase()),
      createdAt:
          _asDateTime(data['createdAt']) ??
          _asDateTime(data['updatedAt']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      chatId: _s(data['chatId']).isEmpty ? null : _s(data['chatId']),
      confidenceScore: data['confidenceScore'] is num
          ? (data['confidenceScore'] as num).toDouble()
          : null,
    );
  }

  ClaimLifecycleStatus _statusFromString(String value) {
    switch (value) {
      case 'pending':
        return ClaimLifecycleStatus.pending;
      case 'approved':
      case 'accepted':
        return ClaimLifecycleStatus.approved;
      case 'rejected':
        return ClaimLifecycleStatus.rejected;
      case 'completed':
      case 'recovered':
        return ClaimLifecycleStatus.completed;
      case 'verified':
        return ClaimLifecycleStatus.verified;
      case 'locked':
        return ClaimLifecycleStatus.locked;
      case 'finder_confirmed':
        return ClaimLifecycleStatus.finderConfirmed;
      case 'admin_approved':
        return ClaimLifecycleStatus.adminApproved;
      case 'approved_legacy':
      case 'approvedlegacy':
        return ClaimLifecycleStatus.approvedLegacy;
      default:
        return ClaimLifecycleStatus.unknown;
    }
  }

  DateTime? _asDateTime(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  Future<ClaimResult> _createClaimClientSide({
    required String itemId,
    required List<String> answers,
  }) async {
    final claimantId = _auth.currentUser?.uid ?? '';
    if (claimantId.isEmpty) {
      return ClaimResult.failure('User not authenticated');
    }

    final normalizedItemId = itemId.trim();
    if (normalizedItemId.isEmpty) {
      return ClaimResult.failure('Item id is required.');
    }

    final normalizedAnswers = answers
        .map((answer) => answer.trim())
        .where((answer) => answer.isNotEmpty)
        .toList();
    if (normalizedAnswers.isEmpty) {
      return ClaimResult.failure('Please answer all claim questions.');
    }

    try {
      final itemRef = _firestore.collection('items').doc(normalizedItemId);
      final userRef = _firestore.collection('users').doc(claimantId);
      final itemSnap = await itemRef.get();
      final userSnap = await userRef.get();

      if (!userSnap.exists) {
        return ClaimResult.failure('User profile not found.');
      }
      if (!itemSnap.exists) {
        return ClaimResult.failure('Item not found.');
      }

      final userData = userSnap.data() ?? const <String, dynamic>{};
      final accountStatus = _s(userData['status']).toLowerCase();
      if (accountStatus.isNotEmpty && accountStatus != 'active') {
        return ClaimResult.failure('Account is not active.');
      }

      final itemData = itemSnap.data() ?? const <String, dynamic>{};
      final finderId = _s(itemData['reporterId']).isNotEmpty
          ? _s(itemData['reporterId'])
          : _s(itemData['userId']);
      if (finderId.isEmpty) {
        return ClaimResult.failure('Item finder is missing.');
      }
      if (finderId == claimantId) {
        return ClaimResult.failure('Finder cannot claim own item.');
      }
      if (_s(itemData['type']).toLowerCase() != 'found') {
        return ClaimResult.failure('Only found items can be claimed.');
      }

      final itemStatus = _s(itemData['status']).toLowerCase();
      if (!_isAvailableStatus(itemStatus)) {
        return ClaimResult.failure('Item not available.');
      }

      final questionCount = _questionCount(itemData);
      if (questionCount > 0 && normalizedAnswers.length < questionCount) {
        return ClaimResult.failure('Please answer all claim questions.');
      }

      final existingClaimSnap = await _firestore
          .collection('claims')
          .where('itemId', isEqualTo: normalizedItemId)
          .where('claimantId', isEqualTo: claimantId)
          .limit(1)
          .get();

      final existingDoc = existingClaimSnap.docs.isEmpty
          ? null
          : existingClaimSnap.docs.first;
      final existingData = existingDoc?.data() ?? const <String, dynamic>{};
      final existingStatus = _s(existingData['status']).toLowerCase();
      final attempts = _intValue(existingData['attempts']);

      if (attempts >= 2) {
        return ClaimResult.failure('Max attempts reached for this item.');
      }
      if (existingStatus == 'pending') {
        return ClaimResult.failure('A claim for this item is already pending.');
      }
      if (existingStatus == 'approved' ||
          existingStatus == 'accepted' ||
          existingStatus == 'completed' ||
          existingStatus == 'recovered') {
        return ClaimResult.failure('This claim has already been processed.');
      }

      final claimRef =
          existingDoc?.reference ?? _firestore.collection('claims').doc();
      final reviewRef = claimRef.collection('private').doc('review');

      await _firestore.runTransaction((tx) async {
        tx.set(claimRef, {
          'claimId': claimRef.id,
          'itemId': normalizedItemId,
          'claimantId': claimantId,
          'finderId': finderId,
          'ownerId': finderId,
          'answerCount': normalizedAnswers.length,
          'status': 'pending',
          'attempts': attempts,
          'rejectionReason': null,
          'createdAt': existingDoc == null
              ? FieldValue.serverTimestamp()
              : existingData['createdAt'] ?? FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
          'reviewedAt': null,
          'reviewedBy': null,
          'chatId': null,
          'confidenceScore': null,
          'confidenceMode': null,
          'confidenceQuestionCount': null,
          'trustConfidenceAppliedAt': null,
        }, SetOptions(merge: true));
        tx.set(reviewRef, {
          'claimantId': claimantId,
          'finderId': finderId,
          'ownerId': finderId,
          'answers': normalizedAnswers,
          'answerCount': normalizedAnswers.length,
          if (existingDoc == null) 'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });

      return ClaimResult.success(
        message: 'Claim submitted. The finder can now review your answers.',
        claimId: claimRef.id,
        status: 'pending',
      );
    } catch (e) {
      return ClaimResult.failure(_friendlyError(e));
    }
  }

  Future<ClaimResult> _approveClaimClientSide(String claimId) async {
    final actorId = _auth.currentUser?.uid ?? '';
    final normalizedClaimId = claimId.trim();
    if (actorId.isEmpty) {
      return ClaimResult.failure('User not authenticated');
    }
    if (normalizedClaimId.isEmpty) {
      return ClaimResult.failure('Claim id is required.');
    }

    final claimRef = _firestore.collection('claims').doc(normalizedClaimId);
    var itemId = '';
    var chatId = '';
    var claimantId = '';
    var finderId = '';
    var confidenceScore = 0.0;
    var confidenceQuestionCount = 0;

    try {
      await _firestore.runTransaction((tx) async {
        final claimSnap = await tx.get(claimRef);
        if (!claimSnap.exists) {
          throw StateError('Claim not found.');
        }
        final claimData = claimSnap.data() ?? const <String, dynamic>{};
        finderId = _s(claimData['finderId']).isNotEmpty
            ? _s(claimData['finderId'])
            : _s(claimData['ownerId']);
        claimantId = _s(claimData['claimantId']);
        itemId = _s(claimData['itemId']);
        final status = _s(claimData['status']).toLowerCase();

        if (finderId != actorId) {
          throw StateError('Only the finder can approve this claim.');
        }
        if (status != 'pending') {
          throw StateError('Only pending claims can be approved.');
        }
        if (itemId.isEmpty || claimantId.isEmpty) {
          throw StateError('Claim data is incomplete.');
        }

        final itemRef = _firestore.collection('items').doc(itemId);
        final itemSnap = await tx.get(itemRef);
        if (!itemSnap.exists) {
          throw StateError('Item not found.');
        }
        final reviewSnap = await tx.get(
          claimRef.collection('private').doc('review'),
        );
        final itemStatus = _s(itemSnap.data()?['status']).toLowerCase();
        if (!_isAvailableStatus(itemStatus)) {
          throw StateError('Item is no longer available.');
        }
        final itemData = itemSnap.data() ?? const <String, dynamic>{};
        final reviewData = reviewSnap.data() ?? const <String, dynamic>{};
        final answers = _stringList(reviewData['answers']);
        final questions = _stringList(itemData['verificationQuestions']);
        confidenceQuestionCount = max(questions.length, answers.length);
        confidenceScore = _estimateManualReviewConfidence(
          answers: answers,
          questions: questions,
          approved: true,
          attempts: _intValue(claimData['attempts']),
        );

        chatId = _existingOrDerivedChatId(
          itemId: itemId,
          finderId: finderId,
          claimantId: claimantId,
          currentChatId: _s(claimData['chatId']),
        );

        tx.set(claimRef, {
          'status': 'approved',
          'chatId': chatId,
          'approvedAt': FieldValue.serverTimestamp(),
          'approvedBy': actorId,
          'reviewedAt': FieldValue.serverTimestamp(),
          'reviewedBy': actorId,
          'confidenceScore': confidenceScore,
          'confidenceMode': 'manual_review_client_v1',
          'confidenceQuestionCount': confidenceQuestionCount,
          'trustConfidenceAppliedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        tx.set(itemRef, {
          'status': 'claimed',
          'activeClaimId': normalizedClaimId,
          'claimedBy': claimantId,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        tx.set(_firestore.collection('chats').doc(chatId), {
          'chatId': chatId,
          'claimId': normalizedClaimId,
          'itemId': itemId,
          'participants': [finderId, claimantId],
          'createdAt': FieldValue.serverTimestamp(),
          'lastMessage': 'Claim approved',
          'lastMessageAt': FieldValue.serverTimestamp(),
          'lastMessageSenderId': actorId,
        }, SetOptions(merge: true));
      });
    } catch (e) {
      return ClaimResult.failure(_friendlyError(e));
    }

    final warnings = <String>[];

    try {
      await _rejectOtherPendingClaims(
        itemId: itemId,
        selectedClaimId: normalizedClaimId,
      );
    } catch (e) {
      warnings.add('other_claims_sync_failed');
      _logNonBlockingFailure(
        context: 'reject_other_pending_claims',
        claimId: normalizedClaimId,
        error: e,
      );
    }

    try {
      await Future.wait([
        if (claimantId.isNotEmpty)
          _trustSyncService.syncUserTrust(
            userId: claimantId,
            relatedClaimId: normalizedClaimId,
          ),
        if (finderId.isNotEmpty)
          _trustSyncService.syncUserTrust(
            userId: finderId,
            relatedClaimId: normalizedClaimId,
          ),
      ]);
    } catch (e) {
      warnings.add('trust_sync_failed');
      _logNonBlockingFailure(
        context: 'approval_trust_sync',
        claimId: normalizedClaimId,
        error: e,
      );
    }

    if (chatId.isNotEmpty) {
      try {
        await _firestore
            .collection('chats')
            .doc(chatId)
            .collection('messages')
            .add({
              'senderId': actorId,
              'message':
                  'Request approved. Continue to chat inbox to plan the meetup.',
              'timestamp': FieldValue.serverTimestamp(),
              'read': false,
              'deleted': false,
              'system': true,
            });
      } catch (e) {
        warnings.add('chat_intro_failed');
        _logNonBlockingFailure(
          context: 'approval_intro_message',
          claimId: normalizedClaimId,
          error: e,
        );
      }
    }

    return ClaimResult.success(
      message:
          'Request approved. The claimant can continue to chat inbox to plan the meetup.',
      claimId: normalizedClaimId,
      chatId: chatId,
      status: 'approved',
      confidenceScore: confidenceScore,
      riskFlags: warnings,
    );
  }

  Future<ClaimResult> _rejectClaimClientSide(String claimId) async {
    final actorId = _auth.currentUser?.uid ?? '';
    final normalizedClaimId = claimId.trim();
    if (actorId.isEmpty) {
      return ClaimResult.failure('User not authenticated');
    }
    if (normalizedClaimId.isEmpty) {
      return ClaimResult.failure('Claim id is required.');
    }

    try {
      final claimRef = _firestore.collection('claims').doc(normalizedClaimId);
      var attempts = 0;
      var claimantId = '';
      var confidenceScore = 0.0;
      var confidenceQuestionCount = 0;

      await _firestore.runTransaction((tx) async {
        final claimSnap = await tx.get(claimRef);
        if (!claimSnap.exists) {
          throw StateError('Claim not found.');
        }
        final claimData = claimSnap.data() ?? const <String, dynamic>{};
        claimantId = _s(claimData['claimantId']);
        final finderId = _s(claimData['finderId']).isNotEmpty
            ? _s(claimData['finderId'])
            : _s(claimData['ownerId']);
        final itemId = _s(claimData['itemId']);
        final status = _s(claimData['status']).toLowerCase();

        if (finderId != actorId) {
          throw StateError('Only the finder can reject this claim.');
        }
        if (status != 'pending') {
          throw StateError('Only pending claims can be rejected.');
        }
        if (itemId.isEmpty) {
          throw StateError('Claim item is missing.');
        }

        final reviewSnap = await tx.get(
          claimRef.collection('private').doc('review'),
        );
        final itemSnap = await tx.get(
          _firestore.collection('items').doc(itemId),
        );
        final reviewData = reviewSnap.data() ?? const <String, dynamic>{};
        final itemData = itemSnap.data() ?? const <String, dynamic>{};
        final answers = _stringList(reviewData['answers']);
        final questions = _stringList(itemData['verificationQuestions']);
        confidenceQuestionCount = max(questions.length, answers.length);
        confidenceScore = _estimateManualReviewConfidence(
          answers: answers,
          questions: questions,
          approved: false,
          attempts: _intValue(claimData['attempts']),
        );

        attempts = _intValue(claimData['attempts']) + 1;
        tx.set(claimRef, {
          'status': 'rejected',
          'attempts': attempts,
          'rejectionReason': attempts >= 2
              ? 'max_attempts_reached'
              : 'finder_rejected',
          'reviewedAt': FieldValue.serverTimestamp(),
          'reviewedBy': actorId,
          'confidenceScore': confidenceScore,
          'confidenceMode': 'manual_review_client_v1',
          'confidenceQuestionCount': confidenceQuestionCount,
          'trustConfidenceAppliedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });

      if (claimantId.isNotEmpty) {
        await _trustSyncService.syncUserTrust(
          userId: claimantId,
          relatedClaimId: normalizedClaimId,
        );
      }

      return ClaimResult.success(
        message: attempts >= 2
            ? 'Claim rejected. This user has reached the max attempts for this item.'
            : 'Claim rejected.',
        claimId: normalizedClaimId,
        status: 'rejected',
      );
    } catch (e) {
      return ClaimResult.failure(_friendlyError(e));
    }
  }

  Future<ClaimResult> _markClaimRecoveredClientSide(String claimId) async {
    final actorId = _auth.currentUser?.uid ?? '';
    final normalizedClaimId = claimId.trim();
    if (actorId.isEmpty) {
      return ClaimResult.failure('User not authenticated');
    }
    if (normalizedClaimId.isEmpty) {
      return ClaimResult.failure('Claim id is required.');
    }

    try {
      final claimRef = _firestore.collection('claims').doc(normalizedClaimId);
      var claimantId = '';
      var finderId = '';

      await _firestore.runTransaction((tx) async {
        final claimSnap = await tx.get(claimRef);
        if (!claimSnap.exists) {
          throw StateError('Claim not found.');
        }
        final claimData = claimSnap.data() ?? const <String, dynamic>{};
        finderId = _s(claimData['finderId']).isNotEmpty
            ? _s(claimData['finderId'])
            : _s(claimData['ownerId']);
        claimantId = _s(claimData['claimantId']);
        final itemId = _s(claimData['itemId']);
        final status = _s(claimData['status']).toLowerCase();

        if (finderId != actorId) {
          throw StateError('Only the finder can mark the item recovered.');
        }
        if (status != 'approved' && status != 'accepted') {
          throw StateError('Only approved claims can be completed.');
        }
        if (itemId.isEmpty || claimantId.isEmpty) {
          throw StateError('Claim data is incomplete.');
        }

        tx.set(claimRef, {
          'status': 'completed',
          'completedAt': FieldValue.serverTimestamp(),
          'completedBy': actorId,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        tx.set(_firestore.collection('items').doc(itemId), {
          'status': 'recovered',
          'activeClaimId': normalizedClaimId,
          'claimedBy': claimantId,
          'resolvedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });

      await Future.wait([
        if (claimantId.isNotEmpty)
          _trustSyncService.syncUserTrust(
            userId: claimantId,
            relatedClaimId: normalizedClaimId,
          ),
        if (finderId.isNotEmpty)
          _trustSyncService.syncUserTrust(
            userId: finderId,
            relatedClaimId: normalizedClaimId,
          ),
      ]);

      return ClaimResult.success(
        message: 'Item marked as recovered.',
        claimId: normalizedClaimId,
        status: 'completed',
      );
    } catch (e) {
      return ClaimResult.failure(_friendlyError(e));
    }
  }

  Future<void> _rejectOtherPendingClaims({
    required String itemId,
    required String selectedClaimId,
  }) async {
    if (itemId.trim().isEmpty) return;
    final otherPending = await _firestore
        .collection('claims')
        .where('itemId', isEqualTo: itemId)
        .where('status', isEqualTo: 'pending')
        .get();
    if (otherPending.docs.every((doc) => doc.id == selectedClaimId)) {
      return;
    }

    final batch = _firestore.batch();
    for (final doc in otherPending.docs) {
      if (doc.id == selectedClaimId) continue;
      batch.set(doc.reference, {
        'status': 'rejected',
        'rejectionReason': 'item_claimed_elsewhere',
        'reviewedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
    await batch.commit();
  }

  String _existingOrDerivedChatId({
    required String itemId,
    required String finderId,
    required String claimantId,
    required String currentChatId,
  }) {
    final normalizedCurrent = currentChatId.trim();
    if (normalizedCurrent.isNotEmpty &&
        normalizedCurrent != '_' &&
        normalizedCurrent != '__') {
      return normalizedCurrent;
    }
    final sorted = [finderId.trim(), claimantId.trim()]..sort();
    final safeItemId = itemId.trim().isEmpty ? 'item' : itemId.trim();
    return '${safeItemId}_${sorted.first}_${sorted.last}';
  }

  bool _isAvailableStatus(String status) {
    return status == 'open' || status == 'available' || status == 'matched';
  }

  int _questionCount(Map<String, dynamic> itemData) {
    final raw = itemData['verificationQuestions'];
    if (raw is! List) return 0;
    return raw
        .map((value) => _s(value))
        .where((value) => value.isNotEmpty)
        .length;
  }

  List<String> _stringList(dynamic value) {
    if (value is! List) return const <String>[];
    return value
        .map((entry) => _s(entry))
        .where((entry) => entry.isNotEmpty)
        .toList();
  }

  double _estimateManualReviewConfidence({
    required List<String> answers,
    required List<String> questions,
    required bool approved,
    required int attempts,
  }) {
    final normalizedAnswers = answers
        .map((answer) => _normalizeAnswerText(answer))
        .where((answer) => answer.isNotEmpty)
        .toList();
    if (normalizedAnswers.isEmpty) {
      return approved ? 0.62 : 0.12;
    }

    final avgRichness =
        normalizedAnswers
            .map(_answerRichnessScore)
            .fold<double>(0, (total, value) => total + value) /
        normalizedAnswers.length;
    final avgQuestionWeight = questions.isEmpty
        ? 1.0
        : questions
                  .map(_inferQuestionWeight)
                  .fold<double>(0, (total, value) => total + value) /
              questions.length;
    final questionBoost = ((avgQuestionWeight - 1) / 2).clamp(0, 1).toDouble();
    final attemptPenalty = max(0, attempts - 1) * 0.06;
    final base = approved ? 0.72 : 0.18;
    final score =
        (0.72 * base) +
        (0.18 * avgRichness) +
        (0.10 * questionBoost) -
        attemptPenalty;
    return score.clamp(0, 1).toDouble();
  }

  String _normalizeAnswerText(String value) {
    return value
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  double _answerRichnessScore(String answer) {
    final normalized = _normalizeAnswerText(answer);
    if (normalized.isEmpty) return 0;
    final tokens = normalized
        .split(' ')
        .where((token) => token.length > 1)
        .toSet();
    final tokenScore = (tokens.length / 4).clamp(0, 1).toDouble();
    final lengthScore = (normalized.length / 18).clamp(0, 1).toDouble();
    return ((0.55 * tokenScore) + (0.45 * lengthScore)).clamp(0, 1).toDouble();
  }

  double _inferQuestionWeight(String prompt) {
    final normalized = _normalizeAnswerText(prompt);
    if (normalized.isEmpty) return 1;
    if (RegExp(
      r'(serial|engraved|initial|hidden|inside|lining|compartment|battery|unique|scratch|dent|damage|underneath|secret)',
    ).hasMatch(normalized)) {
      return 3;
    }
    if (RegExp(
      r'(sticker|logo|brand|model|keychain|zipper|pattern|case|cover|charger|lock screen)',
    ).hasMatch(normalized)) {
      return 2;
    }
    return 1;
  }

  String _friendlyError(Object error) {
    final raw = error.toString().trim();
    if (raw.isEmpty) return 'Claim operation failed.';
    if (raw.startsWith('Exception:')) {
      return raw.replaceFirst('Exception:', '').trim();
    }
    if (raw.startsWith('Bad state:')) {
      return raw.replaceFirst('Bad state:', '').trim();
    }
    if (raw.startsWith('StateError:')) {
      return raw.replaceFirst('StateError:', '').trim();
    }
    return raw;
  }

  void _logNonBlockingFailure({
    required String context,
    required String claimId,
    required Object error,
  }) {
    // These follow-up steps should not flip a successful approval into a failure.
    // Logging keeps the issue visible during live debugging.
    // ignore: avoid_print
    print('[ClaimRepository][$context][$claimId] $error');
  }

  int _intValue(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(_s(value)) ?? 0;
  }

  String _s(dynamic value) => (value ?? '').toString().trim();
}
