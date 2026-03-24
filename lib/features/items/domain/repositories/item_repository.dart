import 'package:find_it/features/items/domain/entities/item_claim.dart';
import 'package:find_it/features/items/domain/entities/lost_found_item.dart';

abstract class ItemRepository {
  Future<List<LostFoundItem>> getOpenItems({ItemType? filter});
  Future<LostFoundItem?> getItemById(String id);
  Future<void> reportItem(LostFoundItem item);
  Future<ItemClaim> submitClaim({
    required String itemId,
    required String claimantId,
    required Map<String, String> verificationAnswers,
  });
  Future<void> markResolved(String itemId);
}

