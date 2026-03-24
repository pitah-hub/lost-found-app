import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:find_it/app/app_actions.dart';
import 'package:find_it/features/claims/data/repositories/firebase_claim_repository.dart';
import 'package:find_it/features/claims/data/services/firebase_claim_auth_service.dart';
import 'package:find_it/features/claims/domain/repositories/claim_repository.dart';
import 'package:find_it/features/claims/domain/services/claim_auth_service.dart';
import 'package:find_it/features/claims/domain/usecases/accept_claim_use_case.dart';
import 'package:find_it/features/claims/domain/usecases/claim_use_case.dart';
import 'package:find_it/features/claims/domain/usecases/confirm_return_use_case.dart';
import 'package:find_it/features/claims/domain/usecases/complete_claim_use_case.dart';
import 'package:find_it/features/claims/domain/usecases/reject_claim_use_case.dart';
import 'package:find_it/features/auth/data/repositories/firebase_auth_repository.dart';
import 'package:find_it/features/auth/domain/repositories/auth_repository.dart';
import 'package:find_it/features/matching/data/services/smart_match_service.dart';
import 'package:find_it/features/notifications/data/services/notification_service.dart';

// 1. Core Firebase Providers
final firebaseAuthProvider = Provider<FirebaseAuth>(
  (ref) => FirebaseAuth.instance,
);
final firestoreProvider = Provider<FirebaseFirestore>(
  (ref) => FirebaseFirestore.instance,
);

// 2. Auth State (Login/Logout Check)
final authStateProvider = StreamProvider<User?>((ref) {
  return ref.watch(firebaseAuthProvider).authStateChanges();
});

// 3. Repositories
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return FirebaseAuthRepository(ref.watch(firebaseAuthProvider));
});

final appActionsProvider = Provider<AppActions>((ref) {
  return AppActions(
    ref.watch(firestoreProvider),
    ref.watch(firebaseAuthProvider),
  );
});

final claimAuthServiceProvider = Provider<ClaimAuthService>((ref) {
  return FirebaseClaimAuthService(
    ref.watch(firebaseAuthProvider),
    ref.watch(firestoreProvider),
  );
});

final claimRepositoryProvider = Provider<ClaimRepository>((ref) {
  return FirebaseClaimRepository(
    ref.watch(firestoreProvider),
    ref.watch(firebaseAuthProvider),
  );
});

final claimUseCaseProvider = Provider<ClaimUseCase>((ref) {
  return ClaimUseCase(
    repository: ref.watch(claimRepositoryProvider),
    authService: ref.watch(claimAuthServiceProvider),
  );
});

final acceptClaimUseCaseProvider = Provider<AcceptClaimUseCase>((ref) {
  return AcceptClaimUseCase(ref.watch(claimRepositoryProvider));
});

final rejectClaimUseCaseProvider = Provider<RejectClaimUseCase>((ref) {
  return RejectClaimUseCase(ref.watch(claimRepositoryProvider));
});

final completeClaimUseCaseProvider = Provider<CompleteClaimUseCase>((ref) {
  return CompleteClaimUseCase(ref.watch(claimRepositoryProvider));
});

final confirmReturnUseCaseProvider = Provider<ConfirmReturnUseCase>((ref) {
  return ConfirmReturnUseCase(ref.watch(claimRepositoryProvider));
});

final notificationServiceProvider = Provider<NotificationService>((ref) {
  return NotificationService(
    FirebaseMessaging.instance,
    ref.watch(firestoreProvider),
  );
});

final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.system);
final appPushNotificationsEnabledProvider = StateProvider<bool>((ref) => true);
final emailNotificationsEnabledProvider = StateProvider<bool>((ref) => false);
final matchAlertsEnabledProvider = StateProvider<bool>((ref) => true);
final claimUpdatesEnabledProvider = StateProvider<bool>((ref) => true);
final chatMessagesEnabledProvider = StateProvider<bool>((ref) => true);
final meetupRemindersEnabledProvider = StateProvider<bool>((ref) => true);

// 4. DATA STREAMS (The Missing Links)

// A. Stream of ALL Lost Items (For Home Page)
final itemsStreamProvider = StreamProvider<List<Map<String, dynamic>>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value(<Map<String, dynamic>>[]);

  return ref
      .watch(firestoreProvider)
      .collection('items')
      .orderBy('createdAt', descending: true) // Newest first
      .snapshots()
      .map(
        (snapshot) => snapshot.docs.map((doc) {
          final data = doc.data();
          data['id'] = doc.id; // crucial for clicking items
          return data;
        }).toList(),
      );
});

final currentUserProfileProvider = StreamProvider<Map<String, dynamic>?>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value(null);

  return ref
      .watch(firestoreProvider)
      .collection('users')
      .doc(user.uid)
      .snapshots()
      .map((doc) {
        if (!doc.exists) return null;
        final data = doc.data() ?? <String, dynamic>{};
        data['id'] = doc.id;
        return data;
      });
});

final currentUserTrustScoreProvider = StreamProvider<int>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value(0);

  return ref
      .watch(firestoreProvider)
      .collection('users')
      .doc(user.uid)
      .snapshots()
      .map((doc) {
        if (!doc.exists) return 0;
        final data = doc.data() ?? const <String, dynamic>{};
        final trustScore = data['trustScore'];
        if (trustScore is int) return trustScore;
        if (trustScore is num) return trustScore.toInt();
        return int.tryParse(_string(trustScore)) ?? 0;
      });
});

final userItemStatsProvider = StreamProvider<Map<String, int>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) {
    return Stream.value({'posted': 0, 'recovered': 0, 'found': 0});
  }

  return ref
      .watch(firestoreProvider)
      .collection('items')
      .where('reporterId', isEqualTo: user.uid)
      .snapshots()
      .map((snapshot) {
        var posted = 0;
        var recovered = 0;
        var found = 0;

        for (final doc in snapshot.docs) {
          final data = doc.data();
          final status = _string(data['status']).toLowerCase();
          if (status == 'deleted') continue;

          posted += 1;
          if (status == 'resolved' ||
              status == 'returned' ||
              status == 'recovered') {
            recovered += 1;
          }
          if (_string(data['type']).toLowerCase() == 'found') found += 1;
        }

        return {'posted': posted, 'recovered': recovered, 'found': found};
      });
});

final userClaimsProvider = StreamProvider<List<Map<String, dynamic>>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value([]);

  final firestore = ref.watch(firestoreProvider);
  final controller = StreamController<List<Map<String, dynamic>>>();

  List<Map<String, dynamic>> finderClaims = [];
  List<Map<String, dynamic>> claimantClaims = [];

  void emitCombined() {
    final mergedById = <String, Map<String, dynamic>>{};
    for (final claim in [...finderClaims, ...claimantClaims]) {
      final claimId = _string(claim['claimId']).isEmpty
          ? (_string(claim['id']).isEmpty
                ? '${_string(claim['itemId'])}_${_claimSortTime(claim).millisecondsSinceEpoch}'
                : _string(claim['id']))
          : _string(claim['claimId']);
      mergedById[claimId] = claim;
    }

    final list = mergedById.values.toList()
      ..sort((a, b) => _claimSortTime(b).compareTo(_claimSortTime(a)));
    if (!controller.isClosed) controller.add(list);
  }

  final finderSub = firestore
      .collection('claims')
      .where('finderId', isEqualTo: user.uid)
      .snapshots()
      .listen((snap) {
        finderClaims = snap.docs.map((doc) {
          final data = doc.data();
          data['id'] = doc.id;
          data['claimId'] = data['claimId'] ?? doc.id;
          return data;
        }).toList();
        emitCombined();
      }, onError: controller.addError);

  final claimantSub = firestore
      .collection('claims')
      .where('claimantId', isEqualTo: user.uid)
      .snapshots()
      .listen((snap) {
        claimantClaims = snap.docs.map((doc) {
          final data = doc.data();
          data['id'] = doc.id;
          data['claimId'] = data['claimId'] ?? doc.id;
          return data;
        }).toList();
        emitCombined();
      }, onError: controller.addError);

  ref.onDispose(() async {
    await finderSub.cancel();
    await claimantSub.cancel();
    await controller.close();
  });

  return controller.stream;
});

final currentUserMatchRecordsProvider = StreamProvider<List<SmartMatchRecord>>((
  ref,
) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value(const <SmartMatchRecord>[]);

  final firestore = ref.watch(firestoreProvider);
  final controller = StreamController<List<SmartMatchRecord>>();

  List<SmartMatchRecord> asSource = const <SmartMatchRecord>[];
  List<SmartMatchRecord> asTarget = const <SmartMatchRecord>[];

  void emit() {
    final mergedById = <String, SmartMatchRecord>{};
    for (final match in [...asSource, ...asTarget]) {
      mergedById[match.id] = match;
    }
    final records = mergedById.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    if (!controller.isClosed) controller.add(records);
  }

  final sourceSub = firestore
      .collection('matches')
      .where('sourceOwnerId', isEqualTo: user.uid)
      .snapshots()
      .listen((snapshot) {
        asSource = snapshot.docs.map(SmartMatchRecord.fromSnapshot).toList();
        emit();
      }, onError: controller.addError);

  final targetSub = firestore
      .collection('matches')
      .where('targetOwnerId', isEqualTo: user.uid)
      .snapshots()
      .listen((snapshot) {
        asTarget = snapshot.docs.map(SmartMatchRecord.fromSnapshot).toList();
        emit();
      }, onError: controller.addError);

  ref.onDispose(() async {
    await sourceSub.cancel();
    await targetSub.cancel();
    await controller.close();
  });

  return controller.stream;
});

final currentUserMatchSummariesProvider =
    Provider<Map<String, SmartMatchItemSummary>>((ref) {
      final records =
          ref.watch(currentUserMatchRecordsProvider).valueOrNull ??
          const <SmartMatchRecord>[];
      return SmartMatchService.buildItemSummaryIndex(records);
    });

@immutable
class MatchItemQuery {
  MatchItemQuery(Iterable<String> itemIds)
    : itemIds = List.unmodifiable(
        itemIds
            .map((id) => id.trim())
            .where((id) => id.isNotEmpty)
            .toSet()
            .toList()
          ..sort(),
      );

  final List<String> itemIds;

  @override
  bool operator ==(Object other) {
    return other is MatchItemQuery && listEquals(other.itemIds, itemIds);
  }

  @override
  int get hashCode => Object.hashAll(itemIds);
}

final matchSummariesForItemsProvider =
    StreamProvider.family<Map<String, SmartMatchItemSummary>, MatchItemQuery>((
      ref,
      query,
    ) {
      if (query.itemIds.isEmpty) {
        return Stream.value(const <String, SmartMatchItemSummary>{});
      }

      final firestore = ref.watch(firestoreProvider);
      final controller = StreamController<Map<String, SmartMatchItemSummary>>();
      final chunks = _chunkStrings(query.itemIds, 10);
      final subscriptions =
          <StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>[];
      final sourceByChunk = <String, List<SmartMatchRecord>>{};
      final targetByChunk = <String, List<SmartMatchRecord>>{};

      void emit() {
        final mergedById = <String, SmartMatchRecord>{};
        for (final records in sourceByChunk.values) {
          for (final record in records) {
            mergedById[record.id] = record;
          }
        }
        for (final records in targetByChunk.values) {
          for (final record in records) {
            mergedById[record.id] = record;
          }
        }
        final summaries = SmartMatchService.buildItemSummaryIndex(
          mergedById.values,
        );
        if (!controller.isClosed) controller.add(summaries);
      }

      for (final chunk in chunks) {
        final chunkKey = chunk.join('|');
        subscriptions.add(
          firestore
              .collection('matches')
              .where('sourceItemId', whereIn: chunk)
              .snapshots()
              .listen((snapshot) {
                sourceByChunk[chunkKey] = snapshot.docs
                    .map(SmartMatchRecord.fromSnapshot)
                    .toList();
                emit();
              }, onError: controller.addError),
        );
        subscriptions.add(
          firestore
              .collection('matches')
              .where('candidateItemId', whereIn: chunk)
              .snapshots()
              .listen((snapshot) {
                targetByChunk[chunkKey] = snapshot.docs
                    .map(SmartMatchRecord.fromSnapshot)
                    .toList();
                emit();
              }, onError: controller.addError),
        );
      }

      ref.onDispose(() async {
        for (final sub in subscriptions) {
          await sub.cancel();
        }
        await controller.close();
      });

      return controller.stream;
    });

// B. Stream of MY Chats (For Chats Page)
final userChatsProvider = StreamProvider<List<Map<String, dynamic>>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value([]);

  return ref
      .watch(firestoreProvider)
      .collection('chats')
      .where('participants', arrayContains: user.uid)
      .snapshots()
      .map(
        (snap) =>
            snap.docs.map((doc) {
                final data = doc.data();
                data['chatId'] = doc.id;
                return data;
              }).toList()
              ..sort((a, b) => _chatSortTime(b).compareTo(_chatSortTime(a))),
      );
});

DateTime _chatSortTime(Map<String, dynamic> chat) {
  final dynamic value =
      chat['lastMessageAt'] ?? chat['lastTimestamp'] ?? chat['createdAt'];
  if (value == null) return DateTime.fromMillisecondsSinceEpoch(0);
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) {
    return DateTime.tryParse(value) ?? DateTime.fromMillisecondsSinceEpoch(0);
  }
  return DateTime.fromMillisecondsSinceEpoch(0);
}

DateTime _claimSortTime(Map<String, dynamic> claim) {
  final dynamic value =
      claim['updatedAt'] ??
      claim['reviewedAt'] ??
      claim['createdAt'] ??
      claim['timestamp'];
  if (value == null) return DateTime.fromMillisecondsSinceEpoch(0);
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) {
    return DateTime.tryParse(value) ?? DateTime.fromMillisecondsSinceEpoch(0);
  }
  return DateTime.fromMillisecondsSinceEpoch(0);
}

String _string(dynamic value) => (value ?? '').toString().trim();

List<List<String>> _chunkStrings(List<String> values, int size) {
  if (values.isEmpty || size <= 0) return const <List<String>>[];
  final chunks = <List<String>>[];
  for (var i = 0; i < values.length; i += size) {
    final end = (i + size < values.length) ? i + size : values.length;
    chunks.add(values.sublist(i, end));
  }
  return chunks;
}
