import 'package:find_it/features/items/domain/entities/item_claim.dart';
import 'package:find_it/features/items/domain/repositories/item_repository.dart';

class SubmitClaimUseCase {
  SubmitClaimUseCase(this._itemRepository);

  final ItemRepository _itemRepository;

  Future<ItemClaim> call({
    required String itemId,
    required String claimantId,
    required Map<String, String> verificationAnswers,
  }) {
    return _itemRepository.submitClaim(
      itemId: itemId,
      claimantId: claimantId,
      verificationAnswers: verificationAnswers,
    );
  }
}

