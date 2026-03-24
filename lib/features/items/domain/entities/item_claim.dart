enum ClaimStatus {
  pending,
  verified,
  locked,
  finderConfirmed,
  adminApproved,
  accepted,
  completed,
  approved,
  rejected,
}

class ItemClaim {
  const ItemClaim({
    required this.id,
    required this.itemId,
    required this.claimantId,
    required this.finderId,
    required this.verificationAnswers,
    required this.status,
    required this.chatSessionId,
    required this.createdAt,
  });

  final String id;
  final String itemId;
  final String claimantId;
  final String finderId;
  final Map<String, String> verificationAnswers;
  final ClaimStatus status;
  final String chatSessionId;
  final DateTime createdAt;
}
