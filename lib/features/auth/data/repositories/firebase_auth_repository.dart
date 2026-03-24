import 'package:firebase_auth/firebase_auth.dart';
import 'package:find_it/features/auth/domain/repositories/auth_repository.dart';

class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository(this._firebaseAuth, {this.allowedDomain = "student.embuni.ac.ke"});

  final FirebaseAuth _firebaseAuth;
  final String? allowedDomain;

  @override
  bool isAllowedDomain(User? user) {
    if (user?.email == null) return false;
    final email = user!.email!.toLowerCase();
    return email.endsWith('@${allowedDomain!.toLowerCase()}');
  }

  @override
  Stream<User?> authStateChanges() => _firebaseAuth.authStateChanges();

  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    final credential = await _firebaseAuth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    
    // Safety check: sign out immediately if they somehow used a non-uni email
    if (!isAllowedDomain(credential.user)) {
      await _firebaseAuth.signOut();
      throw FirebaseAuthException(
        code: 'invalid-email-domain',
        message: 'Access restricted to @student.embuni.ac.ke accounts.',
      );
    }
    return credential;
  }

  @override
  Future<UserCredential> createUserWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    if (!email.toLowerCase().endsWith('@student.embuni.ac.ke')) {
      throw FirebaseAuthException(
        code: 'invalid-email-domain',
        message: 'Please use your official University student email.',
      );
    }
    return await _firebaseAuth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
  }

  @override
  Future<void> signOut() => _firebaseAuth.signOut();
}