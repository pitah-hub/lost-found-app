import 'package:find_it/features/claims/domain/models/claim_result.dart';
import 'package:find_it/features/claims/domain/repositories/claim_repository.dart';
import 'package:find_it/features/claims/domain/services/claim_auth_service.dart';

class ClaimUseCase {
  ClaimUseCase({
    required ClaimRepository repository,
    required ClaimAuthService authService,
  }) : _repository = repository,
       _authService = authService;

  final ClaimRepository _repository;
  final ClaimAuthService _authService;

  Future<ClaimResult> execute({
    required String itemId,
    required List<String> answers,
  }) async {
    final user = await _authService.getCurrentUser();
    if (user == null) {
      return ClaimResult.failure('User not authenticated');
    }

    if (answers.isEmpty || answers.any((a) => a.trim().isEmpty)) {
      return ClaimResult.failure('Please answer all claim questions');
    }

    return _repository.createClaim(
      itemId: itemId,
      answers: answers.map((a) => a.trim()).toList(),
    );
  }
}
