import 'package:find_it/features/chat/domain/entities/chat_message.dart';

abstract class ChatRepository {
  Future<List<ChatMessage>> getMessages(String chatId);
  Stream<List<ChatMessage>> watchMessages(String chatId);
  Future<void> sendMessage(ChatMessage message);
}

