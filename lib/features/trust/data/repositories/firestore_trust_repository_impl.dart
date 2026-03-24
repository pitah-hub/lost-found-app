import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:find_it/features/shared/domain/entities/user_profile.dart';
import 'package:find_it/features/trust/domain/entities/trust_transaction.dart';
import 'package:find_it/features/trust/domain/repositories/trust_repository.dart';

class FirestoreTrustRepositoryImpl implements TrustRepository {
  FirestoreTrustRepositoryImpl(this._firestore, this._auth);

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection('users');
  CollectionReference<Map<String, dynamic>> get _trustLogs =>
      _firestore.collection('trustLogs');
  CollectionReference<Map<String, dynamic>> get _trustRequests =>
      _firestore.collection('trustRequests');

  @override
  Future<void> addTransaction(TrustTransaction transaction) async {
    await _trustRequests.doc(transaction.id).set({
      'userId': transaction.userId,
      'actionType': _actionTypeFromReason(transaction.reason),
      'pointsCandidate': transaction.changeAmount,
      'relatedItemId': transaction.relatedItemId,
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<UserProfile> getCurrentUser() async {
    final firebaseUser = _auth.currentUser;
    if (firebaseUser == null) {
      throw StateError('No authenticated user.');
    }
    return _getOrCreateUser(
      firebaseUser.uid,
      firebaseUser.email,
      firebaseUser.displayName,
    );
  }

  @override
  Future<DateTime?> getLastVerifiedReturnRewardAt(String userId) async {
    final snapshot = await _users.doc(userId).get();
    final data = snapshot.data();
    if (data == null) return null;
    final ts = data['lastVerifiedReturnRewardAt'];
    if (ts is Timestamp) return ts.toDate();
    return null;
  }

  @override
  Future<List<TrustTransaction>> getTransactionsForUser(String userId) async {
    final query = await _trustLogs.where('userId', isEqualTo: userId).get();
    final rows = query.docs.map((doc) {
      final d = doc.data();
      return TrustTransaction(
        id: d['id'] as String? ?? doc.id,
        userId: d['userId'] as String? ?? userId,
        changeAmount: _scoreFromLog(d),
        reason: _reasonFromActionType(d['actionType'] as String?),
        relatedItemId: d['relatedItemId'] as String? ?? '',
        timestamp: (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      );
    }).toList();

    rows.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return rows;
  }

  @override
  Future<UserProfile> getUserById(String userId) async {
    final snapshot = await _users.doc(userId).get();
    final data = snapshot.data();
    if (data == null) {
      final fallback = UserProfile(
        id: userId,
        email: '$userId@example.com',
        displayName: 'Community User',
        profilePicUrl: '',
        avatarIcon: 'person',
        trustScore: 0,
        itemsReturned: 0,
        peopleHelped: 0,
        dateJoined: DateTime.now(),
      );
      await saveUser(fallback);
      return fallback;
    }
    return _fromMap(userId, data);
  }

  @override
  Future<void> saveUser(UserProfile user) async {
    await _users.doc(user.id).set({
      'email': user.email,
      'name': user.displayName,
      'displayName': user.displayName,
      'profilePicUrl': user.profilePicUrl,
      'avatarIcon': user.avatarIcon,
      'trustScore': user.trustScore,
      'itemsReturned': user.itemsReturned,
      'peopleHelped': user.peopleHelped,
      'dateJoined': Timestamp.fromDate(user.dateJoined),
    }, SetOptions(merge: true));
  }

  @override
  Future<void> setLastVerifiedReturnRewardAt(
    String userId,
    DateTime when,
  ) async {
    await _users.doc(userId).set({
      'lastVerifiedReturnRewardAt': Timestamp.fromDate(when),
    }, SetOptions(merge: true));
  }

  Future<UserProfile> _getOrCreateUser(
    String uid,
    String? email,
    String? displayName,
  ) async {
    final snapshot = await _users.doc(uid).get();
    final data = snapshot.data();
    if (data != null) {
      return _fromMap(uid, data);
    }

    final seeded = UserProfile(
      id: uid,
      email: email ?? '$uid@example.com',
      displayName: displayName ?? 'Campus User',
      profilePicUrl: '',
      avatarIcon: 'person',
      trustScore: 0,
      itemsReturned: 0,
      peopleHelped: 0,
      dateJoined: DateTime.now(),
    );
    await _users.doc(uid).set({
      'name': seeded.displayName,
      'email': seeded.email,
      'role': 'user',
      'trustScore': 0,
      'createdAt': FieldValue.serverTimestamp(),
      'displayName': seeded.displayName,
      'profilePicUrl': '',
      'avatarIcon': 'person',
      'itemsReturned': 0,
      'peopleHelped': 0,
      'dateJoined': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    return seeded;
  }

  Future<UserProfile> _fromMap(String uid, Map<String, dynamic> data) async {
    final trustScore = _toInt(data['trustScore']);
    return UserProfile(
      id: uid,
      email: data['email'] as String? ?? '$uid@example.com',
      displayName:
          data['name'] as String? ??
          data['displayName'] as String? ??
          'Campus User',
      profilePicUrl: data['profilePicUrl'] as String? ?? '',
      avatarIcon: data['avatarIcon'] as String? ?? 'person',
      trustScore: trustScore,
      itemsReturned: data['itemsReturned'] as int? ?? 0,
      peopleHelped: data['peopleHelped'] as int? ?? 0,
      dateJoined:
          (data['createdAt'] as Timestamp?)?.toDate() ??
          (data['dateJoined'] as Timestamp?)?.toDate() ??
          DateTime.now(),
    );
  }

  int _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse((value ?? '').toString()) ?? 0;
  }

  int _scoreFromLog(Map<String, dynamic> log) {
    final points = log['points'];
    if (points is int) return points;
    switch (log['actionType'] as String? ?? '') {
      case 'report_found':
        return 5;
      case 'successful_return':
        return 10;
      case 'false_claim':
        return -5;
      default:
        return 0;
    }
  }

  String _reasonFromActionType(String? actionType) {
    switch (actionType ?? '') {
      case 'report_found':
        return 'Report Found Item';
      case 'successful_return':
        return 'Verified Return';
      case 'false_claim':
        return 'False Claim';
      default:
        return 'Trust Log';
    }
  }

  String _actionTypeFromReason(String reason) {
    final normalized = reason.toLowerCase();
    if (normalized.contains('found')) return 'report_found';
    if (normalized.contains('return')) return 'successful_return';
    if (normalized.contains('false')) return 'false_claim';
    return 'manual_review';
  }
}
