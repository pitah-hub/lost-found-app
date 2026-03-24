import 'package:find_it/data/local/in_memory_store.dart';
import 'package:find_it/features/items/domain/entities/item_claim.dart';
import 'package:find_it/features/items/domain/entities/lost_found_item.dart';
import 'package:find_it/features/items/domain/repositories/item_repository.dart';

class ItemRepositoryImpl implements ItemRepository {
  ItemRepositoryImpl(this._store);

  final InMemoryStore _store;

  @override
  Future<List<LostFoundItem>> getOpenItems({ItemType? filter}) async {
    final open = _store.items.where(
      (item) => item.status != ItemStatus.resolved && item.status != ItemStatus.recovered,
    );
    if (filter == null) return open.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return open.where((item) => item.type == filter).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<LostFoundItem?> getItemById(String id) async {
    for (final item in _store.items) {
      if (item.id == id) return item;
    }
    return null;
  }

  @override
  Future<void> reportItem(LostFoundItem item) async {
    _store.items = [item, ..._store.items];
  }

  @override
  Future<ItemClaim> submitClaim({
    required String itemId,
    required String claimantId,
    required Map<String, String> verificationAnswers,
  }) async {
    final claimId = DateTime.now().microsecondsSinceEpoch.toString();
    final finderId = (await getItemById(itemId))?.reporterId ?? '';
    final claim = ItemClaim(
      id: claimId,
      itemId: itemId,
      claimantId: claimantId,
      finderId: finderId,
      verificationAnswers: verificationAnswers,
      status: ClaimStatus.pending,
      chatSessionId: 'claim_chat_$claimId',
      createdAt: DateTime.now(),
    );

    _store.claims = [claim, ..._store.claims];

    return claim;
  }

  @override
  Future<void> markResolved(String itemId) async {
    _store.items = _store.items.map((item) {
      if (item.id != itemId) return item;
      return item.copyWith(status: ItemStatus.resolved);
    }).toList();
  }
}

