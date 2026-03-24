import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:find_it/features/chat/domain/entities/chat_message.dart';
import 'package:find_it/features/chat/domain/repositories/chat_repository.dart';

class FirestoreChatRepositoryImpl implements ChatRepository {
  FirestoreChatRepositoryImpl(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _messages(String chatId) {
    return _firestore.collection('chats').doc(chatId).collection('messages');
  }

  @override
  Future<List<ChatMessage>> getMessages(String chatId) async {
    final snap = await _messages(chatId).orderBy('timestamp').get();
    return snap.docs.map(_fromDoc).toList();
  }

  @override
  Stream<List<ChatMessage>> watchMessages(String chatId) {
    return _messages(chatId).orderBy('timestamp').snapshots().map((snapshot) {
      return snapshot.docs.map(_fromDoc).toList();
    });
  }

  @override
  Future<void> sendMessage(ChatMessage message) async {
    await _messages(message.chatId).doc(message.id).set({
      'id': message.id,
      'chatId': message.chatId,
      'senderId': message.senderId,
      'message': message.content,
      'timestamp': Timestamp.fromDate(message.timestamp),
      'read': false,
    });
  }

  ChatMessage _fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    return ChatMessage(
      id: data['id'] as String? ?? doc.id,
      chatId: data['chatId'] as String? ?? '',
      senderId: data['senderId'] as String? ?? '',
      content: data['message'] as String? ?? data['content'] as String? ?? '',
      timestamp: (data['timestamp'] as Timestamp?)?.toDate() ?? DateTime.now(),
      isSystem: false,
    );
  }
}

