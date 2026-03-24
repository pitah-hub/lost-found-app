import 'package:find_it/data/local/in_memory_store.dart';
import 'package:find_it/features/shared/domain/entities/user_profile.dart';
import 'package:find_it/features/trust/domain/entities/trust_transaction.dart';
import 'package:find_it/features/trust/domain/repositories/trust_repository.dart';

class TrustRepositoryImpl implements TrustRepository {
  TrustRepositoryImpl(this._store);

  final InMemoryStore _store;

  @override
  Future<void> addTransaction(TrustTransaction transaction) async {
    _store.transactions = [transaction, ..._store.transactions];
  }

  @override
  Future<UserProfile> getCurrentUser() async {
    return _store.users[_store.currentUserId]!;
  }

  @override
  Future<DateTime?> getLastVerifiedReturnRewardAt(String userId) async {
    return _store.verifiedRewardAt[userId];
  }

  @override
  Future<List<TrustTransaction>> getTransactionsForUser(String userId) async {
    return _store.transactions.where((tx) => tx.userId == userId).toList();
  }

  @override
  Future<UserProfile> getUserById(String userId) async {
    return _store.users[userId]!;
  }

  @override
  Future<void> saveUser(UserProfile user) async {
    _store.users[user.id] = user;
  }

  @override
  Future<void> setLastVerifiedReturnRewardAt(String userId, DateTime when) async {
    _store.verifiedRewardAt[userId] = when;
  }
}

