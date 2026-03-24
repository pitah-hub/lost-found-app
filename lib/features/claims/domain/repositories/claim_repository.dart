import 'package:find_it/features/claims/domain/models/claim_record.dart';
import 'package:find_it/features/claims/domain/models/claim_result.dart';

abstract class ClaimRepository {
  Future<ClaimResult> createClaim({
    required String itemId,
    required List<String> answers,
  });

  Future<ClaimResult> acceptClaim(String claimId);

  Future<ClaimResult> rejectClaim(String claimId);

  Future<ClaimResult> completeClaim(String claimId);

  Future<ClaimResult> confirmReturn(String claimId);

  Stream<List<ClaimRecord>> watchUserClaims();

  Stream<List<ClaimRecord>> watchClaimsForItem(String itemId);
}
