import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:find_it/app/providers.dart';
import 'package:find_it/features/presentation/pages/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class TrustProfilePage extends ConsumerStatefulWidget {
  const TrustProfilePage({super.key});

  @override
  ConsumerState<TrustProfilePage> createState() => _TrustProfilePageState();
}

class _TrustProfilePageState extends ConsumerState<TrustProfilePage> {
  int _historyTabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(currentUserProfileProvider);
    final trustAsync = ref.watch(currentUserTrustScoreProvider);
    final statsAsync = ref.watch(userItemStatsProvider);
    final itemsAsync = ref.watch(itemsStreamProvider);
    final claimsAsync = ref.watch(userClaimsProvider);
    final user = ref.watch(firebaseAuthProvider).currentUser;

    final profile = profileAsync.valueOrNull;
    final trustScore =
        trustAsync.valueOrNull ?? int.tryParse(_s(profile?['trustScore'])) ?? 0;
    final stats =
        statsAsync.valueOrNull ??
        const {'posted': 0, 'recovered': 0, 'found': 0};
    final displayName = _displayName(
      profile?['name'],
      user?.displayName,
      user?.email,
    );

    final trustLevel = _trustLevelLabel(trustScore);
    final trustProgress = _trustProgress(trustScore);

    final items = itemsAsync.valueOrNull ?? <Map<String, dynamic>>[];
    final claims = claimsAsync.valueOrNull ?? <Map<String, dynamic>>[];
    final uid = user?.uid ?? '';

    final activePosts =
        items.where((item) => _s(item['reporterId']) == uid).where((item) {
            final status = _s(item['status']).toLowerCase();
            return status != 'deleted' &&
                status != 'resolved' &&
                status != 'returned' &&
                status != 'recovered';
          }).toList()
          ..sort((a, b) => _dt(b['createdAt']).compareTo(_dt(a['createdAt'])));

    final pastClaims =
        claims.where((claim) {
          final status = _s(claim['status']).toLowerCase();
          return status == 'approved' ||
              status == 'accepted' ||
              status == 'completed' ||
              status == 'rejected';
        }).toList()..sort(
          (a, b) => _dt(
            b['reviewedAt'] ?? b['createdAt'],
          ).compareTo(_dt(a['reviewedAt'] ?? a['createdAt'])),
        );

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF121212), Color(0xFF151A24), Color(0xFF111827)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'Profile',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            color: const Color(0xFFF3F7FF),
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const SettingsPage()),
                      ),
                      icon: const Icon(
                        Icons.edit_outlined,
                        color: Color(0xFFDCE6F7),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const SettingsPage()),
                      ),
                      icon: const Icon(
                        Icons.settings_outlined,
                        color: Color(0xFFDCE6F7),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A2232),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFF2E3E57)),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 30,
                        backgroundColor: const Color(0xFF2F4262),
                        backgroundImage: user?.photoURL == null
                            ? null
                            : NetworkImage(user!.photoURL!),
                        child: user?.photoURL == null
                            ? Text(
                                displayName.isEmpty
                                    ? 'U'
                                    : displayName[0].toUpperCase(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 22,
                                ),
                              )
                            : null,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              displayName,
                              style: const TextStyle(
                                color: Color(0xFFF2F7FF),
                                fontWeight: FontWeight.w800,
                                fontSize: 21,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              user?.email ?? 'No email',
                              style: const TextStyle(color: Color(0xFF9EB0CA)),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: Color(0xFF9EB0CA),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _confirmSignOut,
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('Log Out'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFEAF2FF),
                      side: const BorderSide(color: Color(0xFF39527A)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A2232),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFF2E3E57)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text(
                            'Trust Meter',
                            style: TextStyle(
                              color: Color(0xFFE8F1FF),
                              fontWeight: FontWeight.w800,
                              fontSize: 18,
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            onPressed: () => _showTrustInfo(context),
                            icon: const Icon(
                              Icons.info_outline_rounded,
                              color: Color(0xFFA9BDD8),
                              size: 18,
                            ),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 28,
                              minHeight: 28,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        'Trust Level: $trustLevel',
                        style: const TextStyle(
                          color: Color(0xFFC5D2E8),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          minHeight: 10,
                          value: trustProgress,
                          backgroundColor: const Color(0xFF2A3448),
                          valueColor: const AlwaysStoppedAnimation(
                            Color(0xFF4361EE),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '($trustScore pts)',
                        style: const TextStyle(
                          color: Color(0xFF9CB0CB),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _StatBox(
                        icon: Icons.description_outlined,
                        value: '${stats['posted'] ?? 0}',
                        label: 'Posted',
                        color: const Color(0xFF73A9FF),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _StatBox(
                        icon: Icons.volunteer_activism_outlined,
                        value: '${stats['recovered'] ?? 0}',
                        label: 'Recovered',
                        color: const Color(0xFF6FDCA5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _StatBox(
                        icon: Icons.inventory_2_outlined,
                        value: '${stats['found'] ?? 0}',
                        label: 'Found',
                        color: const Color(0xFF7AA8FF),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _StatBox(
                        icon: Icons.history_toggle_off_outlined,
                        value: '${pastClaims.length}',
                        label: 'Past Claims',
                        color: const Color(0xFFFFA57A),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A2232),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: const Color(0xFF2E3E57)),
                  ),
                  child: Row(
                    children: [
                      _HistoryTabButton(
                        label: 'My Active Posts',
                        selected: _historyTabIndex == 0,
                        onTap: () => setState(() => _historyTabIndex = 0),
                      ),
                      _HistoryTabButton(
                        label: 'My Past Claims',
                        selected: _historyTabIndex == 1,
                        onTap: () => setState(() => _historyTabIndex = 1),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                if (_historyTabIndex == 0)
                  _HistoryList(
                    items: activePosts
                        .take(8)
                        .map(
                          (item) => _HistoryRowData(
                            title: _s(item['title']).isEmpty
                                ? _s(item['category'])
                                : _s(item['title']),
                            subtitle:
                                '${_s(item['type']).toUpperCase()} - ${_s(item['status']).toUpperCase()}',
                            trailing: _timeAgo(_dt(item['createdAt'])),
                          ),
                        )
                        .toList(),
                    emptyText: 'No active posts.',
                  )
                else
                  _HistoryList(
                    items: pastClaims
                        .take(8)
                        .map(
                          (claim) => _HistoryRowData(
                            title: 'Item ${_s(claim['itemId'])}',
                            subtitle:
                                'Status: ${_s(claim['status']).toUpperCase()}',
                            trailing: _timeAgo(
                              _dt(claim['reviewedAt'] ?? claim['createdAt']),
                            ),
                          ),
                        )
                        .toList(),
                    emptyText: 'No past claims.',
                  ),
                const SizedBox(height: 10),
                if (profileAsync.isLoading ||
                    trustAsync.isLoading ||
                    statsAsync.isLoading)
                  const Center(child: CircularProgressIndicator()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showTrustInfo(BuildContext context) {
    showDialog<void>(
      context: context,
        builder: (context) => AlertDialog(
          title: const Text('How to improve trust'),
          content: const Text(
          'Complete successful handovers, submit strong claim answers, avoid repeated rejections, and maintain consistent account activity to improve your trust level.',
          ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmSignOut() async {
    final shouldSignOut = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Log out'),
        content: const Text('Do you want to sign out from this account?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (shouldSignOut != true || !mounted) return;

    try {
      await ref.read(authRepositoryProvider).signOut();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not sign out: $e')));
    }
  }
}

class _StatBox extends StatelessWidget {
  const _StatBox({
    required this.icon,
    required this.value,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1A2232),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF2E3E57)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              color: Color(0xFFF2F7FF),
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(label, style: const TextStyle(color: Color(0xFF9FB0C8))),
        ],
      ),
    );
  }
}

class _HistoryTabButton extends StatelessWidget {
  const _HistoryTabButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 170),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: selected ? const Color(0xFF4361EE) : Colors.transparent,
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected ? Colors.white : const Color(0xFFA9BCD7),
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }
}

class _HistoryList extends StatelessWidget {
  const _HistoryList({required this.items, required this.emptyText});

  final List<_HistoryRowData> items;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF1A2232),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFF2E3E57)),
        ),
        child: Text(
          emptyText,
          style: const TextStyle(color: Color(0xFFA7B7CE)),
        ),
      );
    }

    return Column(
      children: items
          .map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF1A2232),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF2E3E57)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.circle, size: 8, color: Color(0xFF4361EE)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            style: const TextStyle(
                              color: Color(0xFFF2F7FF),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            item.subtitle,
                            style: const TextStyle(
                              color: Color(0xFFA7B7CE),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      item.trailing,
                      style: const TextStyle(
                        color: Color(0xFF9AAEC9),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
          .toList(),
    );
  }
}

class _HistoryRowData {
  const _HistoryRowData({
    required this.title,
    required this.subtitle,
    required this.trailing,
  });

  final String title;
  final String subtitle;
  final String trailing;
}

String _displayName(dynamic profileName, String? authName, String? email) {
  final fromProfile = _s(profileName);
  if (fromProfile.isNotEmpty) return fromProfile;
  final fromAuth = _s(authName);
  if (fromAuth.isNotEmpty) return fromAuth;
  final fromEmail = _s(email).split('@').first;
  return fromEmail.isEmpty ? 'User' : fromEmail;
}

String _trustLevelLabel(int score) {
  if (score >= 80) return 'Highly Trusted';
  if (score >= 60) return 'Trusted';
  if (score >= 30) return 'Neutral';
  return 'Risky';
}

double _trustProgress(int score) {
  return (score / 100).clamp(0.0, 1.0);
}

String _s(dynamic value) => (value ?? '').toString().trim();

DateTime _dt(dynamic value) {
  if (value == null) return DateTime.fromMillisecondsSinceEpoch(0);
  if (value is Timestamp) return value.toDate();
  if (value.runtimeType.toString() == 'Timestamp') {
    return value.toDate() as DateTime;
  }
  if (value is DateTime) return value;
  if (value is String) {
    return DateTime.tryParse(value) ?? DateTime.fromMillisecondsSinceEpoch(0);
  }
  return DateTime.fromMillisecondsSinceEpoch(0);
}

String _timeAgo(DateTime time) {
  final diff = DateTime.now().difference(time);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  return '${diff.inDays}d ago';
}
