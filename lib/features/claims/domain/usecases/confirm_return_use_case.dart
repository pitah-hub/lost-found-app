import 'package:find_it/features/claims/domain/models/claim_result.dart';
import 'package:find_it/features/claims/domain/repositories/claim_repository.dart';

class ConfirmReturnUseCase {
  ConfirmReturnUseCase(this._repository);

  final ClaimRepository _repository;

  Future<ClaimResult> execute(String claimId) {
    return _repository.confirmReturn(claimId);
  }
}
