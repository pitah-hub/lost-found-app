import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class NotificationService {
  NotificationService(this._messaging, this._firestore);
  static const int _minPotentialMatchScore = 75;

  final FirebaseMessaging _messaging;
  final FirebaseFirestore _firestore;
  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();

  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _prefsSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _claimsSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _claimApprovedSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _matchAlertsSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _adminFlaggedSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _adminTrustReqSub;

  String? _boundUserId;
  String? _boundRole;
  bool _appPushEnabled = true;
  bool _matchAlertsEnabled = true;
  DateTime _startedAt = DateTime.now();

  Future<void> initialize() async {
    await _messaging.requestPermission(alert: true, badge: true, sound: true);
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );
    await _local.initialize(settings);

    _foregroundSub?.cancel();
    _foregroundSub = FirebaseMessaging.onMessage.listen((msg) {
      final title = msg.notification?.title ?? 'Found it';
      final body =
          msg.notification?.body ??
          (msg.data['body']?.toString() ?? 'New alert');
      _showLocal(title: title, body: body);
    });
  }

  Future<void> bindUserContext({
    required String userId,
    required String role,
  }) async {
    if (_boundUserId == userId && _boundRole == role) return;
    _startedAt = DateTime.now();
    _boundUserId = userId;
    _boundRole = role;
    _appPushEnabled = true;

    await _cancelRealtimeSubscriptions();
    await _saveFcmToken(userId);
    _subscribePreferenceUpdates(userId);
    await _subscribeRealtimeAlerts(userId: userId, role: role);
  }

  Future<void> unbind() async {
    _boundUserId = null;
    _boundRole = null;
    await _cancelRealtimeSubscriptions();
  }

  Future<void> _saveFcmToken(String userId) async {
    final token = await _messaging.getToken();
    if (token == null || token.isEmpty) return;
    await _firestore.collection('users').doc(userId).set({
      'fcmTokens': FieldValue.arrayUnion([token]),
      'lastTokenRefreshAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> _subscribeRealtimeAlerts({
    required String userId,
    required String role,
  }) async {
    _claimsSub = _firestore
        .collection('claims')
        .where('finderId', isEqualTo: userId)
        .where('status', whereIn: ['pending', 'approved'])
        .snapshots()
        .listen((snapshot) {
          for (final change in snapshot.docChanges) {
            final data = change.doc.data() ?? const <String, dynamic>{};
            final status = (data['status'] ?? '').toString().toLowerCase();
            final ts = data['createdAt'] as Timestamp?;
            if (ts != null && ts.toDate().isBefore(_startedAt)) continue;
            if (status == 'pending' &&
                change.type == DocumentChangeType.added) {
              _showLocal(
                title: 'New Claim Request',
                body: 'A user submitted a claim for your item.',
              );
            } else if (status == 'approved' &&
                (change.type == DocumentChangeType.modified ||
                    change.type == DocumentChangeType.added)) {
              _showLocal(
                title: 'Claim Approved',
                body:
                    'Chat is now open. Complete the handover and mark it recovered.',
              );
            }
          }
        });

    _claimApprovedSub = _firestore
        .collection('claims')
        .where('claimantId', isEqualTo: userId)
        .where('status', whereIn: ['approved', 'completed', 'rejected'])
        .snapshots()
        .listen((snapshot) {
          for (final change in snapshot.docChanges) {
            if (change.type != DocumentChangeType.modified &&
                change.type != DocumentChangeType.added) {
              continue;
            }
            final data = change.doc.data() ?? const <String, dynamic>{};
            final status = (data['status'] ?? '')
                .toString()
                .trim()
                .toLowerCase();
            final relevantAt =
                (data['updatedAt'] as Timestamp?) ??
                (data['reviewedAt'] as Timestamp?) ??
                (data['createdAt'] as Timestamp?);
            if (relevantAt != null &&
                relevantAt.toDate().isBefore(_startedAt)) {
              continue;
            }
            _showLocal(
              title: status == 'rejected'
                  ? 'Claim Rejected'
                  : status == 'completed'
                  ? 'Item Recovered'
                  : 'Request Approved',
              body: status == 'rejected'
                  ? 'Your request was rejected. Review the item details and try again if you still qualify.'
                  : status == 'completed'
                  ? 'The item was marked recovered. Thank you for using Found it.'
                  : 'Your request was approved. Continue to chat inbox to plan the meetup.',
            );
          }
        });

    _matchAlertsSub = _firestore
        .collection('matchAlerts')
        .where('userId', isEqualTo: userId)
        .where('status', isEqualTo: 'unread')
        .where('matchScore', isGreaterThanOrEqualTo: _minPotentialMatchScore)
        .snapshots()
        .listen((snapshot) async {
          for (final change in snapshot.docChanges) {
            if (change.type != DocumentChangeType.added) continue;
            if (!_matchAlertsEnabled) continue;
            final data = change.doc.data() ?? const <String, dynamic>{};
            final score = data['matchScore'] is num
                ? (data['matchScore'] as num).toInt()
                : int.tryParse((data['matchScore'] ?? '').toString()) ?? 0;
            if (score < _minPotentialMatchScore) continue;

            final sourceTitle = (data['sourceTitle'] ?? 'Item')
                .toString()
                .trim();
            final candidateTitle = (data['candidateTitle'] ?? 'item')
                .toString()
                .trim();
            _showLocal(
              title: 'Match Alert',
              body: 'Potential match $score%: $sourceTitle ↔ $candidateTitle',
            );
            try {
              await _firestore
                  .collection('matchAlerts')
                  .doc(change.doc.id)
                  .set({
                    'status': 'notified',
                    'notifiedAt': FieldValue.serverTimestamp(),
                    'updatedAt': FieldValue.serverTimestamp(),
                  }, SetOptions(merge: true));
            } catch (_) {
              // Non-blocking. Notification still delivered.
            }
          }
        });

    if (role == 'admin') {
      _adminFlaggedSub = _firestore
          .collection('flaggedAccounts')
          .snapshots()
          .listen((snapshot) {
            for (final change in snapshot.docChanges) {
              if (change.type != DocumentChangeType.added &&
                  change.type != DocumentChangeType.modified) {
                continue;
              }
              _showLocal(
                title: 'Admin Alert',
                body: 'Suspicious account activity detected.',
              );
            }
          });

      _adminTrustReqSub = _firestore
          .collection('trustRequests')
          .where('status', isEqualTo: 'pending')
          .snapshots()
          .listen((snapshot) {
            if (snapshot.docChanges.any(
              (c) => c.type == DocumentChangeType.added,
            )) {
              _showLocal(
                title: 'Admin Alert',
                body: 'There are new pending trust requests to review.',
              );
            }
          });
    }
  }

  Future<void> _showLocal({required String title, required String body}) async {
    if (!_appPushEnabled) return;

    const androidDetails = AndroidNotificationDetails(
      'foundit_alerts',
      'Found it Alerts',
      channelDescription:
          'Real-time alerts for matches, claims, and admin events',
      importance: Importance.high,
      priority: Priority.high,
    );
    const details = NotificationDetails(android: androidDetails);
    await _local.show(
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title,
      body,
      details,
    );
  }

  Future<void> _cancelRealtimeSubscriptions() async {
    await _prefsSub?.cancel();
    _prefsSub = null;
    await _claimsSub?.cancel();
    _claimsSub = null;
    await _claimApprovedSub?.cancel();
    _claimApprovedSub = null;
    await _matchAlertsSub?.cancel();
    _matchAlertsSub = null;
    await _adminFlaggedSub?.cancel();
    _adminFlaggedSub = null;
    await _adminTrustReqSub?.cancel();
    _adminTrustReqSub = null;
  }

  void _subscribePreferenceUpdates(String userId) {
    _prefsSub?.cancel();
    _prefsSub = _firestore.collection('users').doc(userId).snapshots().listen((
      snap,
    ) {
      final data = snap.data() ?? const <String, dynamic>{};
      final prefs = data['notificationPrefs'];
      if (prefs is Map && prefs['appPush'] is bool) {
        _appPushEnabled = prefs['appPush'] as bool;
      } else {
        _appPushEnabled = true;
      }
      if (prefs is Map && prefs['matchAlerts'] is bool) {
        _matchAlertsEnabled = prefs['matchAlerts'] as bool;
      } else {
        _matchAlertsEnabled = true;
      }
    });
  }
}
