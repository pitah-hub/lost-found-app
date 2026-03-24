import 'package:cloud_firestore/cloud_firestore.dart';

class TrustFunctionsService {
  TrustFunctionsService(this._firestore);

  final FirebaseFirestore _firestore;

  Future<void> createTrustLog({
    required String actionType,
    required String userId,
  }) async {
    final pointsByAction = <String, int>{
      'report_found': 5,
      'successful_return': 10,
      'false_claim': -5,
    };

    await _firestore.collection('trustRequests').add({
      'userId': userId,
      'actionType': actionType,
      'pointsCandidate': pointsByAction[actionType] ?? 0,
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }
}
