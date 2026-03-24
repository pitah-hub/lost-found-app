enum TrustTier { unverified, neutral, trusted, guardian }

class UserProfile {
  const UserProfile({
    required this.id,
    required this.email,
    required this.displayName,
    required this.profilePicUrl,
    required this.avatarIcon,
    required this.trustScore,
    required this.itemsReturned,
    required this.peopleHelped,
    required this.dateJoined,
  });

  final String id;
  final String email;
  final String displayName;
  final String profilePicUrl;
  final String avatarIcon;
  final int trustScore;
  final int itemsReturned;
  final int peopleHelped;
  final DateTime dateJoined;

  TrustTier get tier {
    if (trustScore < 30) return TrustTier.unverified;
    if (trustScore < 60) return TrustTier.neutral;
    if (trustScore < 80) return TrustTier.trusted;
    return TrustTier.guardian;
  }

  UserProfile copyWith({
    String? id,
    String? email,
    String? displayName,
    String? profilePicUrl,
    String? avatarIcon,
    int? trustScore,
    int? itemsReturned,
    int? peopleHelped,
    DateTime? dateJoined,
  }) {
    return UserProfile(
      id: id ?? this.id,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      profilePicUrl: profilePicUrl ?? this.profilePicUrl,
      avatarIcon: avatarIcon ?? this.avatarIcon,
      trustScore: trustScore ?? this.trustScore,
      itemsReturned: itemsReturned ?? this.itemsReturned,
      peopleHelped: peopleHelped ?? this.peopleHelped,
      dateJoined: dateJoined ?? this.dateJoined,
    );
  }
}
