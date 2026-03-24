import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:find_it/app/providers.dart';
import 'package:find_it/features/presentation/pages/chat_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ActivityPage extends ConsumerStatefulWidget {
  const ActivityPage({super.key});

  @override
  ConsumerState<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends ConsumerState<ActivityPage> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final claimsAsync = ref.watch(userClaimsProvider);
    final itemsAsync = ref.watch(itemsStreamProvider);
    final currentUid = ref.watch(firebaseAuthProvider).currentUser?.uid ?? '';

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
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: Row(
                  children: [
                    Text(
                      'Activity Hub',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            color: const Color(0xFFF3F7FF),
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: () {},
                      icon: const Icon(
                        Icons.notifications_none_rounded,
                        color: Color(0xFFDDE7F7),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _searchController,
                  onChanged: (value) =>
                      setState(() => _query = value.trim().toLowerCase()),
                  style: const TextStyle(color: Color(0xFFE9F1FF)),
                  decoration: InputDecoration(
                    hintText: 'Search claims and item activity...',
                    hintStyle: const TextStyle(color: Color(0xFF9BAAC2)),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      color: Color(0xFF9BAAC2),
                    ),
                    filled: true,
                    fillColor: const Color(0xFF1A2232),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: const BorderSide(color: Color(0xFF2E3E57)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: const BorderSide(color: Color(0xFF2E3E57)),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: claimsAsync.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Failed to load activity: $e',
                        style: const TextStyle(color: Color(0xFFD0DCEE)),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                  data: (claims) {
                    final items =
                        itemsAsync.valueOrNull ?? <Map<String, dynamic>>[];
                    final itemById = <String, Map<String, dynamic>>{
                      for (final item in items)
                        if (_s(item['id']).isNotEmpty) _s(item['id']): item,
                    };

                    final pendingReviewClaims =
                        claims.where((claim) {
                          final status = _s(claim['status']).toLowerCase();
                          final finderId = _s(claim['finderId']).isEmpty
                              ? _s(claim['ownerId'])
                              : _s(claim['finderId']);
                          if (finderId != currentUid || status != 'pending') {
                            return false;
                          }
                          return _matchesSearch(
                            query: _query,
                            claim: claim,
                            item: itemById[_s(claim['itemId'])],
                          );
                        }).toList()..sort(
                          (a, b) => _dt(
                            b['updatedAt'] ?? b['createdAt'],
                          ).compareTo(_dt(a['updatedAt'] ?? a['createdAt'])),
                        );

                    final groups = _buildGroups(
                      claims: claims,
                      items: items,
                      currentUid: currentUid,
                      query: _query,
                    );

                    if (pendingReviewClaims.isEmpty && groups.isEmpty) {
                      return const Center(
                        child: Text(
                          'No activity yet.',
                          style: TextStyle(color: Color(0xFFA8B6CD)),
                        ),
                      );
                    }

                    return ListView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                      children: [
                        if (pendingReviewClaims.isNotEmpty) ...[
                          const _SectionTitle(
                            title: 'Pending Claims',
                            subtitle:
                                'Review claimant answers before opening chat.',
                          ),
                          const SizedBox(height: 10),
                          ...pendingReviewClaims.map(
                            (claim) => Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _PendingClaimCard(
                                claim: claim,
                                item: itemById[_s(claim['itemId'])],
                                onApprove: () =>
                                    _approveClaim(_s(claim['claimId'])),
                                onReject: () =>
                                    _rejectClaim(_s(claim['claimId'])),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (groups.isNotEmpty) ...[
                          const _SectionTitle(
                            title: 'Recent Activity',
                            subtitle:
                                'Track approvals, rejections, and recovered items.',
                          ),
                          const SizedBox(height: 10),
                          ...groups.map(
                            (group) => Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _ActivityGroupCard(
                                group: group,
                                onOpenChat:
                                    (group.chatId.isNotEmpty ||
                                        group.approvedClaimId.isNotEmpty)
                                    ? () => _openChatForGroup(group)
                                    : null,
                                onMarkRecovered:
                                    group.canMarkRecovered &&
                                        group.approvedClaimId.isNotEmpty
                                    ? () =>
                                          _markRecovered(group.approvedClaimId)
                                    : null,
                              ),
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<_ActivityGroup> _buildGroups({
    required List<Map<String, dynamic>> claims,
    required List<Map<String, dynamic>> items,
    required String currentUid,
    required String query,
  }) {
    final itemById = <String, Map<String, dynamic>>{
      for (final item in items)
        if (_s(item['id']).isNotEmpty) _s(item['id']): item,
    };

    final groupsById = <String, _ActivityGroup>{};
    for (final claim in claims) {
      final itemId = _s(claim['itemId']);
      if (itemId.isEmpty) continue;
      final item = itemById[itemId];
      if (!_matchesSearch(query: query, claim: claim, item: item)) continue;

      final group = groupsById.putIfAbsent(
        itemId,
        () => _ActivityGroup(itemId: itemId),
      );
      group.title = _itemTitle(item);
      group.type = _itemType(item);
      group.lastUpdatedAt = _latestOf(
        group.lastUpdatedAt,
        _dt(claim['updatedAt'] ?? claim['reviewedAt'] ?? claim['createdAt']),
      );

      final finderId = _s(claim['finderId']).isEmpty
          ? _s(claim['ownerId'])
          : _s(claim['finderId']);
      final status = _s(claim['status']).toLowerCase();
      final chatId = _s(claim['chatId']);
      if (chatId.isNotEmpty) group.chatId = chatId;
      if (finderId == currentUid && status == 'approved') {
        group.canMarkRecovered = true;
        group.approvedClaimId = _s(claim['claimId']).isEmpty
            ? _s(claim['id'])
            : _s(claim['claimId']);
      }

      switch (status) {
        case 'pending':
          group.pendingClaims += 1;
          break;
        case 'approved':
        case 'accepted':
          group.approvedClaims += 1;
          break;
        case 'completed':
        case 'recovered':
          group.completedClaims += 1;
          break;
        case 'rejected':
          group.rejectedClaims += 1;
          break;
      }
    }

    final groups = groupsById.values.toList()
      ..sort((a, b) => b.lastUpdatedAt.compareTo(a.lastUpdatedAt));
    return groups;
  }

  Future<void> _approveClaim(String claimId) async {
    if (claimId.trim().isEmpty) return;
    final result = await ref.read(acceptClaimUseCaseProvider).execute(claimId);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.message),
        backgroundColor: result.ok
            ? const Color(0xFF1F8B5C)
            : const Color(0xFF9E2F45),
        action: result.ok && (result.chatId ?? '').trim().isNotEmpty
            ? SnackBarAction(
                label: 'Open Chat',
                textColor: Colors.white,
                onPressed: () async {
                  if (!mounted) return;
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ChatPage(chatId: result.chatId!.trim()),
                    ),
                  );
                },
              )
            : null,
      ),
    );
  }

  Future<void> _rejectClaim(String claimId) async {
    if (claimId.trim().isEmpty) return;
    final result = await ref.read(rejectClaimUseCaseProvider).execute(claimId);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(result.message)));
  }

  Future<void> _openChatForGroup(_ActivityGroup group) async {
    try {
      final chatId = group.approvedClaimId.trim().isNotEmpty
          ? await ref
                .read(appActionsProvider)
                .ensureClaimChat(
                  claimId: group.approvedClaimId,
                  fallbackChatId: group.chatId,
                )
          : group.chatId;
      if (!mounted) return;
      if (chatId.trim().isEmpty) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Chat is not ready yet.')));
        return;
      }
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ChatPage(chatId: chatId)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to open chat: $e')));
    }
  }

  Future<void> _markRecovered(String claimId) async {
    if (claimId.trim().isEmpty) return;
    final result = await ref
        .read(confirmReturnUseCaseProvider)
        .execute(claimId);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(result.message)));
  }
}

class _PendingClaimCard extends StatelessWidget {
  const _PendingClaimCard({
    required this.claim,
    required this.item,
    required this.onApprove,
    required this.onReject,
  });

  final Map<String, dynamic> claim;
  final Map<String, dynamic>? item;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final attempts = _intValue(claim['attempts']);
    final claimId = _s(claim['claimId']).isEmpty
        ? _s(claim['id'])
        : _s(claim['claimId']);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1A2232),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF2E3E57)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x2D000000),
            blurRadius: 12,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: const Color(0xFF4361EE).withValues(alpha: 0.18),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.person_search_outlined,
                  color: Color(0xFF8CB0FF),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _itemTitle(item),
                      style: const TextStyle(
                        color: Color(0xFFF2F7FF),
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Claimant: ${_shortUserId(_s(claim['claimantId']))} | Attempt ${attempts + 1} of 2',
                      style: const TextStyle(
                        color: Color(0xFFA6B7CF),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                _timeAgo(_dt(claim['createdAt'])),
                style: const TextStyle(color: Color(0xFF99ABC8), fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Claim answers',
            style: TextStyle(
              color: Color(0xFFE5EEFF),
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          _ClaimAnswersPreview(claimId: claimId),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: onReject,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFFF8A8A),
                    side: const BorderSide(color: Color(0xFF7A3B49)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Reject Claim'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: onApprove,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF4361EE),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Approve Claim'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ClaimAnswersPreview extends StatelessWidget {
  const _ClaimAnswersPreview({required this.claimId});

  final String claimId;

  @override
  Widget build(BuildContext context) {
    if (claimId.isEmpty) {
      return const Text(
        'Claim answers are unavailable.',
        style: TextStyle(color: Color(0xFFAAB9D0)),
      );
    }

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('claims')
          .doc(claimId)
          .collection('private')
          .doc('review')
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Text(
            'Could not load answers.',
            style: TextStyle(color: Color(0xFFFF9A9A)),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: LinearProgressIndicator(minHeight: 2),
          );
        }

        final data = snapshot.data?.data() ?? const <String, dynamic>{};
        final rawAnswers = data['answers'];
        final answers = rawAnswers is List
            ? rawAnswers
                  .map((value) => _s(value))
                  .where((value) => value.isNotEmpty)
                  .toList()
            : <String>[];

        if (answers.isEmpty) {
          return const Text(
            'No answers submitted.',
            style: TextStyle(color: Color(0xFFAAB9D0)),
          );
        }

        return Column(
          children: answers.asMap().entries.map((entry) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF161D2A),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF30415A)),
                ),
                child: Text(
                  'A${entry.key + 1}: ${entry.value}',
                  style: const TextStyle(
                    color: Color(0xFFD7E3F7),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}

class _ActivityGroupCard extends StatelessWidget {
  const _ActivityGroupCard({
    required this.group,
    this.onOpenChat,
    this.onMarkRecovered,
  });

  final _ActivityGroup group;
  final VoidCallback? onOpenChat;
  final VoidCallback? onMarkRecovered;

  @override
  Widget build(BuildContext context) {
    final isFound = group.type == 'found';
    final accent = isFound ? const Color(0xFF6FA8FF) : const Color(0xFFFF9A9A);

    return Container(
      padding: const EdgeInsets.all(12),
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
              Icon(
                isFound ? Icons.inventory_2_outlined : Icons.flag_outlined,
                color: accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${group.title} (${isFound ? 'Found' : 'Lost'})',
                  style: const TextStyle(
                    color: Color(0xFFF2F7FF),
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
              Text(
                _timeAgo(group.lastUpdatedAt),
                style: const TextStyle(color: Color(0xFF99ABC8), fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (group.pendingClaims > 0)
            const _ActivityLine(
              icon: Icons.hourglass_top_rounded,
              color: Color(0xFFFFB86B),
              text: 'Pending finder review',
            ),
          if (group.approvedClaims > 0)
            _ActivityLine(
              icon: Icons.mark_chat_read_outlined,
              color: const Color(0xFF62D39A),
              text: 'Claim approved and chat opened',
              actionLabel: onOpenChat == null ? null : 'Open Chat',
              onAction: onOpenChat,
            ),
          if (group.completedClaims > 0)
            const _ActivityLine(
              icon: Icons.check_circle_outline,
              color: Color(0xFF56C2FF),
              text: 'Item recovered successfully',
            ),
          if (group.rejectedClaims > 0)
            const _ActivityLine(
              icon: Icons.cancel_outlined,
              color: Color(0xFFFF7F7F),
              text: 'Claim rejected',
            ),
          if (onMarkRecovered != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: FilledButton(
                onPressed: onMarkRecovered,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF4361EE),
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(42),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('Mark Item Recovered'),
              ),
            ),
        ],
      ),
    );
  }
}

class _ActivityLine extends StatelessWidget {
  const _ActivityLine({
    required this.icon,
    required this.color,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final Color color;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: Color(0xFFDDE7F7),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (actionLabel != null)
            FilledButton(
              onPressed: onAction,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF4361EE),
                foregroundColor: Colors.white,
                minimumSize: const Size(30, 34),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                actionLabel!,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: Color(0xFFF2F7FF),
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: const TextStyle(
            color: Color(0xFFA6B7CF),
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _ActivityGroup {
  _ActivityGroup({required this.itemId});

  final String itemId;
  String title = 'Item';
  String type = 'item';
  int pendingClaims = 0;
  int approvedClaims = 0;
  int completedClaims = 0;
  int rejectedClaims = 0;
  bool canMarkRecovered = false;
  String approvedClaimId = '';
  String chatId = '';
  DateTime lastUpdatedAt = DateTime.fromMillisecondsSinceEpoch(0);
}

bool _matchesSearch({
  required String query,
  required Map<String, dynamic> claim,
  required Map<String, dynamic>? item,
}) {
  if (query.isEmpty) return true;
  final haystack = [
    _s(claim['claimId']),
    _s(claim['itemId']),
    _s(claim['claimantId']),
    _s(claim['finderId']),
    _s(claim['status']),
    _itemTitle(item),
    _itemType(item),
  ].join(' ').toLowerCase();
  return haystack.contains(query);
}

String _itemTitle(Map<String, dynamic>? item) {
  if (item == null) return 'Found item';
  final title = _s(item['title']);
  if (title.isNotEmpty) return title;
  final category = _s(item['category']);
  return category.isEmpty ? 'Found item' : category;
}

String _itemType(Map<String, dynamic>? item) {
  if (item == null) return 'item';
  final type = _s(item['type']).toLowerCase();
  return type.isEmpty ? 'item' : type;
}

DateTime _latestOf(DateTime a, DateTime b) => a.isAfter(b) ? a : b;

int _intValue(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(_s(value)) ?? 0;
}

String _shortUserId(String value) {
  if (value.length <= 10) return value;
  return '${value.substring(0, 6)}...${value.substring(value.length - 4)}';
}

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

String _s(dynamic value) => (value ?? '').toString().trim();

String _timeAgo(DateTime time) {
  final diff = DateTime.now().difference(time);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  return '${diff.inDays}d ago';
}
