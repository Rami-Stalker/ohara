import 'package:flutter_riverpod/legacy.dart';
import 'package:ohara/core/result/result.dart';

import 'package:ohara/features/chat/domain/entities/scheduled_message_entity.dart';
import 'package:ohara/features/chat/domain/usecases/scheduled_message_usecases.dart';

/// Her waiting messages in one conversation.
class ScheduledMessagesState {
  const ScheduledMessagesState({
    this.messages = const [],
    this.isLoading = false,
  });

  /// Soonest first.
  final List<ScheduledMessageEntity> messages;
  final bool isLoading;

  bool get isEmpty => messages.isEmpty;

  /// The next one to go — what the strip above the composer names.
  ScheduledMessageEntity? get next => messages.isEmpty ? null : messages.first;
}

/// «جدولة الرسالة» for one conversation.
///
/// The server owns the schedule and does the sending; this only mirrors what
/// is waiting, so she can see it, send it now, or call it off.
class ScheduledMessagesNotifier extends StateNotifier<ScheduledMessagesState> {
  ScheduledMessagesNotifier({
    required String chatId,
    required ScheduledMessageUseCases useCases,
  }) : _chatId = chatId,
       _useCases = useCases,
       super(const ScheduledMessagesState());

  final String _chatId;
  final ScheduledMessageUseCases _useCases;

  Future<void> load() async {
    if (_chatId.isEmpty) return;
    state = ScheduledMessagesState(messages: state.messages, isLoading: true);
    final result = await _useCases.list(_chatId);
    if (!mounted) return;
    state = switch (result) {
      Success(:final data) => ScheduledMessagesState(messages: _sorted(data)),
      // A list that could not be fetched is no reason to stop her talking;
      // what was on screen stays.
      Error() => ScheduledMessagesState(messages: state.messages),
    };
  }

  /// Returns null on success, or the server's reason it was refused.
  Future<String?> schedule(String content, DateTime sendAt) async {
    final result = await _useCases.schedule(
      chatId: _chatId,
      content: content,
      sendAt: sendAt,
    );
    if (!mounted) return null;
    switch (result) {
      case Success(:final data):
        state = ScheduledMessagesState(
          messages: _sorted([...state.messages, data]),
        );
        return null;
      case Error(:final failure):
        return failure.message;
    }
  }

  /// Called off before it went. Removed at once; put back if refused.
  Future<bool> cancel(ScheduledMessageEntity message) async {
    _remove(message.id);
    final result = await _useCases.cancel(_chatId, message.id);
    if (!mounted) return false;
    if (result is Error) {
      state = ScheduledMessagesState(
        messages: _sorted([...state.messages, message]),
      );
      return false;
    }
    return true;
  }

  /// «أرسليها الآن». The message itself arrives over the socket like any
  /// other, so this only has to take it off the waiting list.
  Future<bool> sendNow(ScheduledMessageEntity message) async {
    _remove(message.id);
    final result = await _useCases.sendNow(_chatId, message.id);
    if (!mounted) return false;
    if (result is Error) {
      state = ScheduledMessagesState(
        messages: _sorted([...state.messages, message]),
      );
      return false;
    }
    return true;
  }

  /// A message the server sent at its time reaches this phone as an ordinary
  /// `message.created` carrying `client_id = scheduled:<id>` — the cue to take
  /// it off the waiting list.
  void applyRealtime(Map<String, dynamic> event) {
    if (event['event'] != 'message.created' || event['chat_id'] != _chatId) {
      return;
    }
    final raw = event['message'];
    if (raw is! Map) return;
    final clientId = raw['client_id'];
    if (clientId is! String || !clientId.startsWith('scheduled:')) return;
    _remove(clientId.substring('scheduled:'.length));
  }

  void _remove(String id) {
    if (!state.messages.any((m) => m.id == id)) return;
    state = ScheduledMessagesState(
      messages: [
        for (final m in state.messages)
          if (m.id != id) m,
      ],
    );
  }

  static List<ScheduledMessageEntity> _sorted(
    List<ScheduledMessageEntity> messages,
  ) => [...messages]..sort((a, b) => a.sendAt.compareTo(b.sendAt));
}
