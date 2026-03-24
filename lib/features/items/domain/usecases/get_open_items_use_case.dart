import 'package:find_it/features/items/domain/entities/lost_found_item.dart';
import 'package:find_it/features/items/domain/repositories/item_repository.dart';

class GetOpenItemsUseCase {
  GetOpenItemsUseCase(this._itemRepository);

  final ItemRepository _itemRepository;

  Future<List<LostFoundItem>> call({ItemType? filter}) =>
      _itemRepository.getOpenItems(filter: filter);
}

