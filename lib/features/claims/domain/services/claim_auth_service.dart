class ClaimAuthUser {
  const ClaimAuthUser({required this.uid, required this.isUniversityVerified});

  final String uid;
  final bool isUniversityVerified;
}

abstract class ClaimAuthService {
  Future<ClaimAuthUser?> getCurrentUser();
}
