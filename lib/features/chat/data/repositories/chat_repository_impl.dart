import 'package:find_it/data/local/in_memory_store.dart';
import 'package:find_it/features/chat/domain/entities/chat_message.dart';
import 'package:find_it/features/chat/domain/repositories/chat_repository.dart';

class ChatRepositoryImpl implements ChatRepository {
  ChatRepositoryImpl(this._store);

  final InMemoryStore _store;

  @override
  Future<List<ChatMessage>> getMessages(String chatId) async {
    final msgs = _store.chatMessages[chatId] ?? [];
    return msgs..sort((a, b) => a.timestamp.compareTo(b.timestamp));
  }

  @override
  Stream<List<ChatMessage>> watchMessages(String chatId) async* {
    yield await getMessages(chatId);
  }

  @override
  Future<void> sendMessage(ChatMessage message) async {
    final existing = _store.chatMessages[message.chatId] ?? <ChatMessage>[];
    _store.chatMessages[message.chatId] = [...existing, message];
  }
}

