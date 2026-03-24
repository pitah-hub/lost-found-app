import 'package:find_it/core/trust/trust_score_engine.dart';
import 'package:find_it/features/shared/domain/entities/user_profile.dart';
import 'package:find_it/features/trust/domain/entities/trust_transaction.dart';
import 'package:find_it/features/trust/domain/repositories/trust_repository.dart';

class ApplyTrustActionUseCase {
  ApplyTrustActionUseCase(this._trustRepository);

  final TrustRepository _trustRepository;

  Future<UserProfile> call({
    required String userId,
    required TrustAction action,
    required String reason,
    required String relatedItemId,
  }) async {
    if (action == TrustAction.verifiedReturnFinder) {
      final lastAt = await _trustRepository.getLastVerifiedReturnRewardAt(userId);
      final now = DateTime.now();
      if (lastAt != null &&
          lastAt.year == now.year &&
          lastAt.month == now.month &&
          lastAt.day == now.day) {
        return _trustRepository.getUserById(userId);
      }
      await _trustRepository.setLastVerifiedReturnRewardAt(userId, now);
    }

    final user = await _trustRepository.getUserById(userId);
    final delta = TrustScoreEngine.scoreDelta(action: action, tier: user.tier);

    final updated = user.copyWith(
      trustScore: user.trustScore + delta,
      itemsReturned: action == TrustAction.verifiedReturnFinder
          ? user.itemsReturned + 1
          : user.itemsReturned,
      peopleHelped: action == TrustAction.verifiedReturnFinder
          ? user.peopleHelped + 1
          : user.peopleHelped,
    );

    await _trustRepository.saveUser(updated);
    await _trustRepository.addTransaction(
      TrustTransaction(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        userId: userId,
        changeAmount: delta,
        reason: reason,
        relatedItemId: relatedItemId,
        timestamp: DateTime.now(),
      ),
    );

    return updated;
  }
}

