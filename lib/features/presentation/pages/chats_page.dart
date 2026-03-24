import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:find_it/app/providers.dart';
import 'package:find_it/features/presentation/pages/chat_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ChatsPage extends ConsumerStatefulWidget {
  const ChatsPage({super.key});

  @override
  ConsumerState<ChatsPage> createState() => _ChatsPageState();
}

class _ChatsPageState extends ConsumerState<ChatsPage> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chatsAsync = ref.watch(userChatsProvider);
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
                      'Chats',
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            color: const Color(0xFFF2F7FF),
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _searchController,
                  onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
                  style: const TextStyle(color: Color(0xFFEAF1FF)),
                  decoration: InputDecoration(
                    hintText: 'Search conversations...',
                    hintStyle: const TextStyle(color: Color(0xFF9AAAC3)),
                    prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFF9AAAC3)),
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
                child: chatsAsync.when(
                  loading: () => const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Failed to load chats: $e',
                        style: const TextStyle(color: Color(0xFFD2DEEF)),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                  data: (chats) {
                    final visible = chats.where((chat) {
                      if (_query.isEmpty) return true;
                      final lastMessage = _s(chat['lastMessage']).toLowerCase();
                      final itemId = _s(chat['itemId']).toLowerCase();
                      return lastMessage.contains(_query) || itemId.contains(_query);
                    }).toList()
                      ..sort((a, b) => _dt(b['lastMessageAt'] ?? b['createdAt']).compareTo(_dt(a['lastMessageAt'] ?? a['createdAt'])));

                    if (visible.isEmpty) {
                      return const Center(
                        child: Text(
                          'No chats found.',
                          style: TextStyle(color: Color(0xFFA8B6CD)),
                        ),
                      );
                    }

                    return ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                      itemCount: visible.length,
                      itemBuilder: (context, index) {
                        final chat = visible[index];
                        final chatId = _s(chat['chatId']);
                        final participants = (chat['participants'] is List)
                            ? (chat['participants'] as List).map((e) => e.toString()).toList()
                            : <String>[];
                        final otherUid = participants.firstWhere(
                          (uid) => uid != currentUid,
                          orElse: () => '',
                        );

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _ChatRow(
                            userId: otherUid,
                            itemId: _s(chat['itemId']),
                            message: _s(chat['lastMessage']).isEmpty ? 'Start chatting...' : _s(chat['lastMessage']),
                            timestamp: _dt(chat['lastMessageAt'] ?? chat['createdAt']),
                            onTap: chatId.isEmpty
                                ? null
                                : () => Navigator.push(
                                      context,
                                      MaterialPageRoute(builder: (_) => ChatPage(chatId: chatId)),
                                    ),
                          ),
                        );
                      },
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
}

class _ChatRow extends ConsumerWidget {
  const _ChatRow({
    required this.userId,
    required this.itemId,
    required this.message,
    required this.timestamp,
    required this.onTap,
  });

  final String userId;
  final String itemId;
  final String message;
  final DateTime timestamp;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userFuture = userId.isEmpty
        ? Future.value(const _ChatUser(name: 'User', trustScore: 0))
        : ref.read(firestoreProvider).collection('users').doc(userId).get().then((doc) {
            final data = doc.data() ?? <String, dynamic>{};
            return _ChatUser(
              name: _s(data['name']).isEmpty ? 'User' : _s(data['name']),
              trustScore: int.tryParse(_s(data['trustScore'])) ?? 0,
            );
          });

    return FutureBuilder<_ChatUser>(
      future: userFuture,
      builder: (context, snapshot) {
        final user = snapshot.data ?? const _ChatUser(name: 'User', trustScore: 0);

        return InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Ink(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF1A2232),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF2E3E57)),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: const Color(0xFF2B3C57),
                  child: Text(
                    user.name.isEmpty ? 'U' : user.name[0].toUpperCase(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              user.name,
                              style: const TextStyle(
                                color: Color(0xFFF1F6FF),
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            _timeAgo(timestamp),
                            style: const TextStyle(color: Color(0xFF9BB0C9), fontSize: 11),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Item: ${itemId.isEmpty ? 'Unknown' : itemId}',
                        style: const TextStyle(color: Color(0xFF7AB2FF), fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        message,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xFFC2D0E5)),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Trust ${user.trustScore}',
                        style: const TextStyle(color: Color(0xFF91B7A1), fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Color(0xFFA8B8D0)),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ChatUser {
  const _ChatUser({required this.name, required this.trustScore});

  final String name;
  final int trustScore;
}

String _s(dynamic value) => (value ?? '').toString().trim();

DateTime _dt(dynamic value) {
  if (value == null) return DateTime.fromMillisecondsSinceEpoch(0);
  if (value is Timestamp) return value.toDate();
  if (value.runtimeType.toString() == 'Timestamp') {
    return value.toDate() as DateTime;
  }
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value) ?? DateTime.fromMillisecondsSinceEpoch(0);
  return DateTime.fromMillisecondsSinceEpoch(0);
}

String _timeAgo(DateTime time) {
  final diff = DateTime.now().difference(time);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  return '${diff.inDays}d ago';
}
