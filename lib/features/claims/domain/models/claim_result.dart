class ClaimResult {
  const ClaimResult({
    required this.ok,
    required this.message,
    this.claimId,
    this.chatId,
    this.status,
    this.confidenceScore,
    this.riskFlags = const <String>[],
  });

  final bool ok;
  final String message;
  final String? claimId;
  final String? chatId;
  final String? status;
  final double? confidenceScore;
  final List<String> riskFlags;

  factory ClaimResult.success({
    required String message,
    String? claimId,
    String? chatId,
    String? status,
    double? confidenceScore,
    List<String> riskFlags = const <String>[],
  }) {
    return ClaimResult(
      ok: true,
      message: message,
      claimId: claimId,
      chatId: chatId,
      status: status,
      confidenceScore: confidenceScore,
      riskFlags: riskFlags,
    );
  }

  factory ClaimResult.failure(String message) {
    return ClaimResult(ok: false, message: message);
  }
}
