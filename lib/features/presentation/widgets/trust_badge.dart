import 'package:flutter/material.dart';
import 'package:find_it/features/shared/domain/entities/user_profile.dart';

class TrustBadge extends StatelessWidget {
  const TrustBadge({super.key, required this.tier, required this.score});

  final TrustTier tier;
  final int score;

  @override
  Widget build(BuildContext context) {
    final (color, label) = switch (tier) {
      TrustTier.unverified => (const Color(0xFFFF8A65), 'Risky'),
      TrustTier.neutral => (const Color(0xFF5C8DFF), 'Neutral'),
      TrustTier.trusted => (const Color(0xFF34C759), 'Trusted'),
      TrustTier.guardian => (const Color(0xFF00C2A8), 'Highly Trusted'),
    };

    return Chip(
      avatar: const Icon(Icons.shield_outlined, size: 18),
      label: Text('$label ($score)'),
      backgroundColor: color.withValues(alpha: 0.15),
      side: BorderSide(color: color.withValues(alpha: 0.35)),
    );
  }
}
