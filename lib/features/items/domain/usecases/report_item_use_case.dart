import 'package:find_it/features/items/domain/entities/lost_found_item.dart';
import 'package:find_it/features/items/domain/repositories/item_repository.dart';

class ReportItemUseCase {
  ReportItemUseCase(this._itemRepository);

  final ItemRepository _itemRepository;

  Future<void> call(LostFoundItem item) => _itemRepository.reportItem(item);
}

