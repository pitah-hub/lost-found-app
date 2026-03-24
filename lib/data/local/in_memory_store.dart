import 'package:find_it/features/chat/domain/entities/chat_message.dart';
import 'package:find_it/features/items/domain/entities/item_claim.dart';
import 'package:find_it/features/items/domain/entities/lost_found_item.dart';
import 'package:find_it/features/shared/domain/entities/user_profile.dart';
import 'package:find_it/features/trust/domain/entities/trust_transaction.dart';

class InMemoryStore {
  InMemoryStore() {
    final now = DateTime.now();
    users = {
      'u_1': UserProfile(
        id: 'u_1',
        email: 'student1@example.com',
        displayName: 'Alex Rivera',
        profilePicUrl: '',
        avatarIcon: 'person',
        trustScore: 32,
        itemsReturned: 3,
        peopleHelped: 2,
        dateJoined: now.subtract(const Duration(days: 90)),
      ),
      'u_2': UserProfile(
        id: 'u_2',
        email: 'student2@example.com',
        displayName: 'Jamie Chen',
        profilePicUrl: '',
        avatarIcon: 'shield',
        trustScore: 58,
        itemsReturned: 6,
        peopleHelped: 5,
        dateJoined: now.subtract(const Duration(days: 140)),
      ),
    };

    currentUserId = 'u_1';

    items = [
      LostFoundItem(
        id: 'i_1',
        reporterId: 'u_2',
        type: ItemType.found,
        category: 'Electronics',
        description: 'Black iPhone with cracked corner',
        locationLabel: 'Near Engineering Block',
        status: ItemStatus.open,
        createdAt: now.subtract(const Duration(hours: 5)),
        securityQuestion: 'What wallpaper is on the lock screen?',
      ),
      LostFoundItem(
        id: 'i_2',
        reporterId: 'u_1',
        type: ItemType.lost,
        category: 'ID Card',
        description: 'Student ID in blue holder',
        locationLabel: 'Library 2nd floor',
        status: ItemStatus.open,
        createdAt: now.subtract(const Duration(days: 1)),
      ),
    ];
  }

  late String currentUserId;
  late Map<String, UserProfile> users;
  List<LostFoundItem> items = [];
  List<ItemClaim> claims = [];
  List<TrustTransaction> transactions = [];
  Map<String, DateTime> verifiedRewardAt = {};
  Map<String, List<ChatMessage>> chatMessages = {};
}

