import 'package:find_it/features/shared/domain/entities/user_profile.dart';
import 'package:find_it/features/trust/domain/entities/trust_transaction.dart';

abstract class TrustRepository {
  Future<UserProfile> getCurrentUser();
  Future<UserProfile> getUserById(String userId);
  Future<void> saveUser(UserProfile user);
  Future<List<TrustTransaction>> getTransactionsForUser(String userId);
  Future<void> addTransaction(TrustTransaction transaction);
  Future<DateTime?> getLastVerifiedReturnRewardAt(String userId);
  Future<void> setLastVerifiedReturnRewardAt(String userId, DateTime when);
}

