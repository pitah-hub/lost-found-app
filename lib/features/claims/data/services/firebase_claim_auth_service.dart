import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:find_it/features/claims/domain/services/claim_auth_service.dart';

class FirebaseClaimAuthService implements ClaimAuthService {
  FirebaseClaimAuthService(this._auth, this._firestore);

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  @override
  Future<ClaimAuthUser?> getCurrentUser() async {
    final user = _auth.currentUser;
    if (user == null) return null;

    final email = (user.email ?? '').trim().toLowerCase();
    final tokenVerified = _isUniversityEmail(email);

    var profileVerified = false;
    try {
      final doc = await _firestore.collection('users').doc(user.uid).get();
      final data = doc.data() ?? const <String, dynamic>{};
      final profileEmail = (data['email'] ?? '').toString().trim().toLowerCase();
      profileVerified =
          data['isUniversityVerified'] == true || _isUniversityEmail(profileEmail);
    } catch (_) {
      profileVerified = false;
    }

    return ClaimAuthUser(
      uid: user.uid,
      isUniversityVerified: tokenVerified || profileVerified,
    );
  }

  bool _isUniversityEmail(String email) {
    if (email.isEmpty) return false;
    return email.endsWith('@student.embuni.ac.ke') ||
        email.endsWith('@embuni.ac.ke') ||
        email.endsWith('.edu') ||
        email.contains('.ac.');
  }
}
