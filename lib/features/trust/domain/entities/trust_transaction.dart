class TrustTransaction {
  const TrustTransaction({
    required this.id,
    required this.userId,
    required this.changeAmount,
    required this.reason,
    required this.relatedItemId,
    required this.timestamp,
  });

  final String id;
  final String userId;
  final int changeAmount;
  final String reason;
  final String relatedItemId;
  final DateTime timestamp;
}
