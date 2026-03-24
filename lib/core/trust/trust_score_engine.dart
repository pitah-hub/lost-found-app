import 'package:find_it/features/shared/domain/entities/user_profile.dart';

enum TrustAction {
  reportLost,
  reportFound,
  verifiedReturnFinder,
  ownerVerifiedReturn,
  spamReport,
  falseClaim,
}

class TrustScoreEngine {
  static const Map<TrustAction, int> _weights = {
    TrustAction.reportLost: 1,
    TrustAction.reportFound: 5,
    TrustAction.verifiedReturnFinder: 20,
    TrustAction.ownerVerifiedReturn: 5,
    TrustAction.spamReport: -10,
    TrustAction.falseClaim: -15,
  };

  static int scoreDelta({required TrustAction action, required TrustTier tier}) {
    final weight = _weights[action] ?? 0;
    final alpha = _alphaForTier(tier);
    return (weight * alpha).round();
  }

  static double _alphaForTier(TrustTier tier) {
    switch (tier) {
      case TrustTier.unverified:
        return 1.0;
      case TrustTier.neutral:
        return 0.9;
      case TrustTier.trusted:
        return 0.8;
      case TrustTier.guardian:
        return 0.7;
    }
  }
}

