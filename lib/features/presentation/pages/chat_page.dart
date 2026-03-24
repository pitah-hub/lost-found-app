import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:find_it/app/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ChatPage extends ConsumerStatefulWidget {
  const ChatPage({super.key, required this.chatId});

  final String chatId;

  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage>
    with WidgetsBindingObserver {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();

  Timer? _typingDebounce;
  bool _sending = false;
  bool _typingSent = false;
  String? _lastRenderedMessageId;
  String? _lastReadIncomingMessageId;
  DateTime _lastReadWriteAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _markingRead = false;
  late final FirebaseFirestore _firestore;
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _chatStream;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _messagesStream;
  String _cachedOtherUserId = '';
  Stream<DocumentSnapshot<Map<String, dynamic>>?> _otherUserStream =
      Stream<DocumentSnapshot<Map<String, dynamic>>?>.value(null);
  Stream<DocumentSnapshot<Map<String, dynamic>>?> _otherReadStateStream =
      Stream<DocumentSnapshot<Map<String, dynamic>>?>.value(null);

  @override
  void initState() {
    super.initState();
    _firestore = ref.read(firestoreProvider);
    _chatStream = _firestore.collection('chats').doc(widget.chatId).snapshots();
    _messagesStream = _firestore
        .collection('chats')
        .doc(widget.chatId)
        .collection('messages')
        .orderBy('timestamp')
        .snapshots();
    WidgetsBinding.instance.addObserver(this);
    _messageController.addListener(_onComposerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_setOnline(true));
    });
  }

  void _cacheParticipantStreams(String otherUserId) {
    if (_cachedOtherUserId == otherUserId) return;
    _cachedOtherUserId = otherUserId;

    if (otherUserId.isEmpty) {
      _otherUserStream = Stream<DocumentSnapshot<Map<String, dynamic>>?>.value(
        null,
      );
      _otherReadStateStream =
          Stream<DocumentSnapshot<Map<String, dynamic>>?>.value(null);
      return;
    }

    _otherUserStream = _firestore
        .collection('users')
        .doc(otherUserId)
        .snapshots()
        .map((doc) => doc);
    _otherReadStateStream = _firestore
        .collection('chats')
        .doc(widget.chatId)
        .collection('readState')
        .doc(otherUserId)
        .snapshots()
        .map((doc) => doc);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _typingDebounce?.cancel();
    _messageController.removeListener(_onComposerChanged);
    _messageController.dispose();
    _scrollController.dispose();
    unawaited(_setTyping(false));
    unawaited(_setOnline(false));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_setOnline(true));
      return;
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_setTyping(false));
      unawaited(_setOnline(false));
    }
  }

  void _onComposerChanged() {
    final hasText = _messageController.text.trim().isNotEmpty;
    if (hasText && !_typingSent) {
      _typingSent = true;
      unawaited(_setTyping(true));
    }
    if (!hasText && _typingSent) {
      _typingSent = false;
      unawaited(_setTyping(false));
    }

    _typingDebounce?.cancel();
    if (hasText) {
      _typingDebounce = Timer(const Duration(seconds: 3), () {
        _typingSent = false;
        unawaited(_setTyping(false));
      });
    }
  }

  Future<void> _sendMessage() async {
    final content = _messageController.text.trim();
    if (content.isEmpty || _sending) return;

    setState(() => _sending = true);
    try {
      _typingDebounce?.cancel();
      _typingSent = false;
      await _setTyping(false);
      await ref
          .read(appActionsProvider)
          .sendChatMessage(chatId: widget.chatId, content: content);
      _messageController.clear();
      _scrollToBottom(force: true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to send message: $e')));
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  Future<void> _deleteMessage(String messageId) async {
    try {
      await ref
          .read(appActionsProvider)
          .deleteChatMessage(chatId: widget.chatId, messageId: messageId);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to delete message: $e')));
    }
  }

  Future<void> _promptDeleteMessage({
    required String messageId,
    required bool isMine,
    required bool deleted,
  }) async {
    if (!isMine || deleted) return;
    final confirm = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(
                Icons.delete_outline,
                color: Color(0xFFFF8D8D),
              ),
              title: const Text('Delete message'),
              onTap: () => Navigator.pop(context, true),
            ),
            ListTile(
              leading: const Icon(Icons.close),
              title: const Text('Cancel'),
              onTap: () => Navigator.pop(context, false),
            ),
          ],
        ),
      ),
    );
    if (confirm == true) {
      await _deleteMessage(messageId);
    }
  }

  Future<void> _openReportDialog({
    required String reportedUserId,
    required String reportedName,
  }) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Report User'),
        content: TextField(
          controller: controller,
          minLines: 2,
          maxLines: 4,
          decoration: InputDecoration(
            labelText: 'Reason',
            hintText: 'Describe what happened with $reportedName',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Submit'),
          ),
        ],
      ),
    );
    controller.dispose();

    final reason = (result ?? '').trim();
    if (reason.length < 3) return;

    try {
      await ref
          .read(appActionsProvider)
          .reportChatUser(
            chatId: widget.chatId,
            reportedUserId: reportedUserId,
            reason: reason,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Report submitted. Admins will review it.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to submit report: $e')));
    }
  }

  Future<void> _setTyping(bool value) async {
    final user = ref.read(firebaseAuthProvider).currentUser;
    if (user == null) return;
    await ref
        .read(appActionsProvider)
        .setChatTyping(chatId: widget.chatId, typing: value);
  }

  Future<void> _setOnline(bool value) async {
    final user = ref.read(firebaseAuthProvider).currentUser;
    if (user == null) return;
    await ref
        .read(appActionsProvider)
        .setChatOnline(chatId: widget.chatId, online: value);
  }

  Future<void> _markReadNow(DateTime readAt, {bool force = false}) async {
    final user = ref.read(firebaseAuthProvider).currentUser;
    if (user == null) return;

    if (_markingRead) return;

    final now = DateTime.now();
    if (!force && now.difference(_lastReadWriteAt).inMilliseconds < 900) {
      return;
    }

    _markingRead = true;
    try {
      await ref
          .read(appActionsProvider)
          .markChatRead(chatId: widget.chatId, readAt: readAt);
      _lastReadWriteAt = now;
    } finally {
      _markingRead = false;
    }
  }

  void _onMessagesRendered(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    String currentUserId,
  ) {
    if (docs.isEmpty) return;
    final last = docs.last;
    final lastId = last.id;

    if (_lastRenderedMessageId != lastId) {
      _lastRenderedMessageId = lastId;
      _scrollToBottom(force: true);
    }

    QueryDocumentSnapshot<Map<String, dynamic>>? latestIncoming;
    for (final doc in docs.reversed) {
      final data = doc.data();
      final senderId = _string(data['senderId']);
      final deleted = _asBool(data['deleted']);
      if (senderId != currentUserId && !deleted) {
        latestIncoming = doc;
        break;
      }
    }

    if (latestIncoming == null) return;
    if (_lastReadIncomingMessageId == latestIncoming.id) return;

    _lastReadIncomingMessageId = latestIncoming.id;
    final timestamp =
        _asDateTime(latestIncoming.data()['timestamp']) ?? DateTime.now();
    unawaited(_markReadNow(timestamp, force: true));
  }

  void _scrollToBottom({bool force = false}) {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final distanceFromBottom = position.maxScrollExtent - position.pixels;
    if (!force && distanceFromBottom > 160) return;
    _scrollController.animateTo(
      position.maxScrollExtent,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId =
        ref.watch(firebaseAuthProvider).currentUser?.uid ?? '';
    if (currentUserId.isEmpty) {
      return const Scaffold(
        body: Center(child: Text('Please log in again to open this chat.')),
      );
    }

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _chatStream,
      builder: (context, chatSnapshot) {
        if (chatSnapshot.connectionState == ConnectionState.waiting &&
            !chatSnapshot.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (chatSnapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Text('Failed to load chat: ${chatSnapshot.error}'),
            ),
          );
        }
        final chatDoc = chatSnapshot.data;
        if (chatDoc == null || !chatDoc.exists) {
          return const Scaffold(body: Center(child: Text('Chat not found.')));
        }

        final chatData = chatDoc.data() ?? <String, dynamic>{};
        final participantsRaw = chatData['participants'];
        final participants = participantsRaw is List
            ? participantsRaw
                  .map((e) => e.toString().trim())
                  .where((e) => e.isNotEmpty)
                  .toList()
            : <String>[];
        if (!participants.contains(currentUserId)) {
          return const Scaffold(
            body: Center(child: Text('You do not have access to this chat.')),
          );
        }
        final otherUserId = participants.firstWhere(
          (uid) => uid != currentUserId,
          orElse: () => '',
        );
        _cacheParticipantStreams(otherUserId);

        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>?>(
          stream: _otherUserStream,
          builder: (context, otherUserSnapshot) {
            final otherUser =
                otherUserSnapshot.data?.data() ?? <String, dynamic>{};
            final otherName = _string(otherUser['name']).isEmpty
                ? 'User'
                : _string(otherUser['name']);
            final otherTrust =
                int.tryParse(_string(otherUser['trustScore'])) ?? 0;

            return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>?>(
              stream: _otherReadStateStream,
              builder: (context, readStateSnapshot) {
                final otherReadState =
                    readStateSnapshot.data?.data() ?? const <String, dynamic>{};
                final otherTyping = _asBool(otherReadState['typing']);
                final otherOnline = _asBool(otherReadState['isOnline']);
                final otherLastSeenAt = _asDateTime(
                  otherReadState['lastSeenAt'],
                );
                final otherLastReadAt = _asDateTime(
                  otherReadState['lastReadAt'],
                );

                return Scaffold(
                  backgroundColor: const Color(0xFF0B1424),
                  appBar: AppBar(
                    backgroundColor: const Color(0xFF101C30),
                    titleSpacing: 0,
                    title: Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: const Color(0xFF2F4663),
                          child: Text(
                            otherName.isEmpty
                                ? 'U'
                                : otherName[0].toUpperCase(),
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
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                otherName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFF1F6FF),
                                ),
                              ),
                              Text(
                                _presenceLabel(
                                  typing: otherTyping,
                                  online: otherOnline,
                                  lastSeenAt: otherLastSeenAt,
                                  trustScore: otherTrust,
                                ),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: otherTyping || otherOnline
                                      ? const Color(0xFF6BE192)
                                      : const Color(0xFF9AB0C8),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    actions: [
                      if (otherUserId.isNotEmpty)
                        PopupMenuButton<String>(
                          onSelected: (value) {
                            if (value == 'report') {
                              _openReportDialog(
                                reportedUserId: otherUserId,
                                reportedName: otherName,
                              );
                            }
                          },
                          itemBuilder: (context) => const [
                            PopupMenuItem<String>(
                              value: 'report',
                              child: Text('Report user'),
                            ),
                          ],
                        ),
                    ],
                  ),
                  body: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Color(0xFF0B1424),
                          Color(0xFF16233A),
                          Color(0xFF0D172B),
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    child: Column(
                      children: [
                        if (otherTyping)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                            color: const Color(0x182BCB71),
                            child: const Text(
                              'Typing...',
                              style: TextStyle(
                                color: Color(0xFF9DE7BD),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        Expanded(
                          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                            stream: _messagesStream,
                            builder: (context, messageSnapshot) {
                              if (messageSnapshot.connectionState ==
                                      ConnectionState.waiting &&
                                  !messageSnapshot.hasData) {
                                return const Center(
                                  child: CircularProgressIndicator(),
                                );
                              }
                              if (messageSnapshot.hasError) {
                                return Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(16),
                                    child: Text(
                                      'Failed to load messages: ${messageSnapshot.error}',
                                      style: const TextStyle(
                                        color: Color(0xFFD7E3F1),
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                );
                              }

                              final docs =
                                  messageSnapshot.data?.docs ?? const [];
                              if (docs.isEmpty) {
                                return const Center(
                                  child: Text(
                                    'No messages yet. Start the conversation.',
                                    style: TextStyle(color: Color(0xFF9EB3CB)),
                                  ),
                                );
                              }

                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                _onMessagesRendered(docs, currentUserId);
                              });

                              String lastOwnMessageId = '';
                              for (final doc in docs.reversed) {
                                final data = doc.data();
                                if (_string(data['senderId']) ==
                                    currentUserId) {
                                  lastOwnMessageId = doc.id;
                                  break;
                                }
                              }

                              return ListView.builder(
                                controller: _scrollController,
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  10,
                                  12,
                                  10,
                                ),
                                itemCount: docs.length,
                                itemBuilder: (context, index) {
                                  final doc = docs[index];
                                  final data = doc.data();
                                  final senderId = _string(data['senderId']);
                                  final isMine = senderId == currentUserId;
                                  final deleted = _asBool(data['deleted']);
                                  final timestamp = _asDateTime(
                                    data['timestamp'],
                                  );
                                  final message = deleted
                                      ? 'Message deleted'
                                      : _string(data['message']);

                                  final seenByOther =
                                      otherLastReadAt != null &&
                                      timestamp != null &&
                                      !timestamp.isAfter(otherLastReadAt);
                                  final showReceipt =
                                      isMine && doc.id == lastOwnMessageId;

                                  return _MessageBubble(
                                    text: message,
                                    isMine: isMine,
                                    deleted: deleted,
                                    timeLabel: _timeLabel(timestamp),
                                    showReceipt: showReceipt,
                                    seenByOther: seenByOther,
                                    onLongPress: () => _promptDeleteMessage(
                                      messageId: doc.id,
                                      isMine: isMine,
                                      deleted: deleted,
                                    ),
                                  );
                                },
                              );
                            },
                          ),
                        ),
                        SafeArea(
                          top: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                            child: Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _messageController,
                                    textInputAction: TextInputAction.send,
                                    onSubmitted: (_) => _sendMessage(),
                                    minLines: 1,
                                    maxLines: 4,
                                    decoration: InputDecoration(
                                      hintText: 'Type a message...',
                                      filled: true,
                                      fillColor: const Color(0xFF1A2840),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(18),
                                        borderSide: const BorderSide(
                                          color: Color(0xFF2C3E5E),
                                        ),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(18),
                                        borderSide: const BorderSide(
                                          color: Color(0xFF2C3E5E),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                FilledButton(
                                  onPressed: _sending ? null : _sendMessage,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF43C567),
                                    foregroundColor: Colors.white,
                                    shape: const CircleBorder(),
                                    padding: const EdgeInsets.all(12),
                                  ),
                                  child: _sending
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : const Icon(Icons.send_rounded),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.text,
    required this.isMine,
    required this.deleted,
    required this.timeLabel,
    required this.showReceipt,
    required this.seenByOther,
    required this.onLongPress,
  });

  final String text;
  final bool isMine;
  final bool deleted;
  final String timeLabel;
  final bool showReceipt;
  final bool seenByOther;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final bubbleColor = isMine
        ? const Color(0xFF2DBD65)
        : const Color(0xFF1B2A44);
    final textColor = isMine
        ? const Color(0xFF0D2A1A)
        : const Color(0xFFE6EFFA);
    final radius = BorderRadius.only(
      topLeft: const Radius.circular(14),
      topRight: const Radius.circular(14),
      bottomLeft: Radius.circular(isMine ? 14 : 4),
      bottomRight: Radius.circular(isMine ? 4 : 14),
    );

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: GestureDetector(
          onLongPress: onLongPress,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
              decoration: BoxDecoration(
                color: deleted ? const Color(0xFF344258) : bubbleColor,
                borderRadius: radius,
                border: Border.all(
                  color: deleted ? const Color(0xFF5B6A82) : Colors.transparent,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    text,
                    style: TextStyle(
                      color: deleted ? const Color(0xFFAFBDCF) : textColor,
                      fontSize: 15,
                      fontStyle: deleted ? FontStyle.italic : FontStyle.normal,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        timeLabel,
                        style: TextStyle(
                          fontSize: 11,
                          color: deleted
                              ? const Color(0xFF9FB0C5)
                              : (isMine
                                    ? const Color(0xB30E2D1D)
                                    : const Color(0xFF9CB2CA)),
                        ),
                      ),
                      if (showReceipt) ...[
                        const SizedBox(width: 8),
                        Text(
                          seenByOther ? 'Seen' : 'Sent',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: seenByOther
                                ? const Color(0xFF9CF5BD)
                                : (isMine
                                      ? const Color(0xD60E2D1D)
                                      : const Color(0xFFB1C3D8)),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _string(dynamic value) => (value ?? '').toString().trim();

bool _asBool(dynamic value) => value == true;

DateTime? _asDateTime(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  return null;
}

String _timeLabel(DateTime? dateTime) {
  if (dateTime == null) return '--:--';
  final hour = dateTime.hour.toString().padLeft(2, '0');
  final minute = dateTime.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

String _presenceLabel({
  required bool typing,
  required bool online,
  required DateTime? lastSeenAt,
  required int trustScore,
}) {
  if (typing) return 'typing... - Trust $trustScore';
  if (online) return 'online - Trust $trustScore';
  if (lastSeenAt == null) return 'offline - Trust $trustScore';

  final diff = DateTime.now().difference(lastSeenAt);
  if (diff.inMinutes < 1) return 'last seen just now - Trust $trustScore';
  if (diff.inMinutes < 60) {
    return 'last seen ${diff.inMinutes}m ago - Trust $trustScore';
  }
  if (diff.inHours < 24) {
    return 'last seen ${diff.inHours}h ago - Trust $trustScore';
  }
  return 'last seen ${diff.inDays}d ago - Trust $trustScore';
}
