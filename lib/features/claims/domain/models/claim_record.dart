enum ClaimLifecycleStatus {
  pending,
  approved,
  verified,
  locked,
  finderConfirmed,
  adminApproved,
  accepted,
  rejected,
  completed,
  approvedLegacy,
  unknown,
}

class ClaimRecord {
  const ClaimRecord({
    required this.id,
    required this.itemId,
    required this.claimantId,
    required this.ownerId,
    required this.status,
    required this.createdAt,
    this.chatId,
    this.confidenceScore,
  });

  final String id;
  final String itemId;
  final String claimantId;
  final String ownerId;
  final ClaimLifecycleStatus status;
  final DateTime createdAt;
  final String? chatId;
  final double? confidenceScore;
}
