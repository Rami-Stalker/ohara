// «تعليم كغير مقروءة», the «غير المقروءة» filter, and «جدولة الرسالة».
//
// The inbox filter is a view over the list she already has; marking a
// conversation unread is drawn at once and undone if the server refuses; and
// a scheduled message leaves the waiting list the moment the server's own
// send of it arrives over the socket.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/errors/failure.dart';
import 'package:ohara/core/result/result.dart';
import 'package:ohara/features/chat/domain/entities/chat_thread_entity.dart';
import 'package:ohara/features/chat/domain/entities/scheduled_message_entity.dart';
import 'package:ohara/features/chat/domain/repositories/chat_repository.dart';
import 'package:ohara/features/chat/domain/usecases/get_threads_usecase.dart';
import 'package:ohara/features/chat/domain/usecases/mark_chat_read_usecase.dart';
import 'package:ohara/features/chat/domain/usecases/mark_chat_unread_usecase.dart';
import 'package:ohara/features/chat/domain/usecases/scheduled_message_usecases.dart';
import 'package:ohara/features/chat/domain/usecases/start_conversation_usecase.dart';
import 'package:ohara/features/chat/presentation/providers/chat_notifier.dart';
import 'package:ohara/features/chat/presentation/providers/chat_state.dart';
import 'package:ohara/features/chat/presentation/providers/scheduled_messages_notifier.dart';
import 'package:ohara/features/chat/presentation/widgets/chat_input.dart';
import 'package:ohara/l10n/app_localizations.dart';

ChatThreadEntity _thread(String id, {int unread = 0, bool marked = false}) =>
    ChatThreadEntity(
      id: id,
      title: id,
      avatarUrl: '',
      lastMessage: 'hi',
      unreadCount: unread,
      updatedAt: DateTime(2026, 11, 24),
      markedUnread: marked,
    );

class _Repo implements ChatRepository {
  _Repo(this.threads);
  final List<ChatThreadEntity> threads;
  bool refuse = false;
  final List<String> calls = [];
  final List<ScheduledMessageEntity> scheduled = [];

  @override
  Future<Result<List<ChatThreadEntity>>> getThreads({String? query}) async =>
      Success(threads);

  @override
  Future<Result<void>> markUnread(String chatId) async {
    calls.add('unread:$chatId');
    return refuse ? const Error(ServerFailure('no')) : const Success(null);
  }

  @override
  Future<Result<void>> markRead(String chatId, {String? messageId}) async {
    calls.add('read:$chatId');
    return refuse ? const Error(ServerFailure('no')) : const Success(null);
  }

  @override
  Future<Result<List<ScheduledMessageEntity>>> getScheduled(
    String chatId,
  ) async => Success(scheduled);

  @override
  Future<Result<ScheduledMessageEntity>> scheduleMessage({
    required String chatId,
    required String content,
    required DateTime sendAt,
  }) async {
    if (refuse) return const Error(ServerFailure('اختاري وقتًا لاحقًا'));
    return Success(
      ScheduledMessageEntity(
        id: 's${scheduled.length + 1}',
        chatId: chatId,
        content: content,
        sendAt: sendAt,
      ),
    );
  }

  @override
  Future<Result<void>> cancelScheduled(String chatId, String id) async =>
      refuse ? const Error(ServerFailure('no')) : const Success(null);

  @override
  Future<Result<void>> sendScheduledNow(String chatId, String id) async =>
      const Success(null);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Future.value(const Error<Never>(ServerFailure('not used in this test')));
}

ChatNotifier _inbox(_Repo repo) => ChatNotifier(
  getThreadsUseCase: GetThreadsUseCase(repo),
  startConversationUseCase: StartConversationUseCase(repo),
  markChatReadUseCase: MarkChatReadUseCase(repo),
  markChatUnreadUseCase: MarkChatUnreadUseCase(repo),
  currentUserId: 'me',
);

void main() {
  group('the unread filter', () {
    test('keeps new messages and conversations she marked', () {
      final state = ChatState(
        threads: [
          _thread('a', unread: 2),
          _thread('b'),
          _thread('c', marked: true),
        ],
      );
      expect(state.visibleThreads.length, 3);
      expect(state.unreadThreadCount, 2);
      final unread = state.copyWith(filter: ChatInboxFilter.unread);
      expect(unread.visibleThreads.map((t) => t.id), ['a', 'c']);
    });
  });

  group('mark as unread / read from the inbox', () {
    test('is drawn at once and sent to the server', () async {
      final repo = _Repo([_thread('a')]);
      final inbox = _inbox(repo);
      await inbox.load();

      expect(await inbox.markUnread('a'), isTrue);
      expect(inbox.state.threads.single.markedUnread, isTrue);
      expect(inbox.state.threads.single.hasUnread, isTrue);
      expect(repo.calls, ['unread:a']);

      expect(await inbox.markRead('a'), isTrue);
      expect(inbox.state.threads.single.hasUnread, isFalse);
    });

    test('is put back when the server refuses', () async {
      final repo = _Repo([_thread('a', unread: 3)])..refuse = true;
      final inbox = _inbox(repo);
      await inbox.load();

      expect(await inbox.markRead('a'), isFalse);
      expect(inbox.state.threads.single.unreadCount, 3);
    });

    test('her own read on another phone clears a mark too', () async {
      final repo = _Repo([_thread('a', marked: true)]);
      final inbox = _inbox(repo);
      await inbox.load();
      inbox.applyRealtime({
        'event': 'messages.read',
        'chat_id': 'a',
        'user_id': 'me',
      });
      expect(inbox.state.threads.single.markedUnread, isFalse);
    });
  });

  group('scheduled messages', () {
    ScheduledMessagesNotifier notifier(_Repo repo) => ScheduledMessagesNotifier(
      chatId: 'a',
      useCases: ScheduledMessageUseCases(repo),
    );

    test('are kept soonest first', () async {
      final repo = _Repo(const []);
      final n = notifier(repo);
      final later = DateTime.now().add(const Duration(hours: 5));
      final sooner = DateTime.now().add(const Duration(hours: 1));
      expect(await n.schedule('later', later), isNull);
      expect(await n.schedule('sooner', sooner), isNull);
      expect(n.state.messages.map((m) => m.content), ['sooner', 'later']);
      expect(n.state.next?.content, 'sooner');
    });

    test('a refusal is reported, not added', () async {
      final repo = _Repo(const [])..refuse = true;
      final n = notifier(repo);
      final error = await n.schedule('x', DateTime.now());
      expect(error, 'اختاري وقتًا لاحقًا');
      expect(n.state.isEmpty, isTrue);
    });

    test('leaves the list when the server sends it', () async {
      final repo = _Repo(const []);
      final n = notifier(repo);
      await n.schedule('hi', DateTime.now().add(const Duration(hours: 1)));
      final id = n.state.messages.single.id;

      // Someone else's message, or another conversation: nothing changes.
      n.applyRealtime({
        'event': 'message.created',
        'chat_id': 'b',
        'message': {'client_id': 'scheduled:$id'},
      });
      expect(n.state.messages, hasLength(1));

      n.applyRealtime({
        'event': 'message.created',
        'chat_id': 'a',
        'message': {'client_id': 'scheduled:$id'},
      });
      expect(n.state.isEmpty, isTrue);
    });

    test('a refused cancel puts it back', () async {
      final repo = _Repo(const []);
      final n = notifier(repo);
      await n.schedule('hi', DateTime.now().add(const Duration(hours: 1)));
      repo.refuse = true;
      expect(await n.cancel(n.state.messages.single), isFalse);
      expect(n.state.messages, hasLength(1));
    });
  });

  group('the composer', () {
    Widget host(ChatInput input) => MaterialApp(
      locale: const Locale('ar'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Align(alignment: Alignment.bottomCenter, child: input),
      ),
    );

    testWidgets('a long press on send schedules instead of sending', (
      tester,
    ) async {
      final sent = <String>[];
      final scheduled = <String>[];
      await tester.pumpWidget(
        host(
          ChatInput(
            onSend: sent.add,
            onSchedule: (text) async {
              scheduled.add(text);
              return true;
            },
          ),
        ),
      );
      await tester.enterText(find.byType(EditableText), 'صباح الخير');
      await tester.pump();
      await tester.longPress(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      expect(scheduled, ['صباح الخير']);
      expect(sent, isEmpty);
      // Scheduled, so the field is cleared.
      expect(find.text('صباح الخير'), findsNothing);
    });

    testWidgets('backing out of the schedule keeps her words', (tester) async {
      await tester.pumpWidget(
        host(ChatInput(onSend: (_) {}, onSchedule: (_) async => false)),
      );
      await tester.enterText(find.byType(EditableText), 'مساء الخير');
      await tester.pump();
      await tester.longPress(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
      expect(find.text('مساء الخير'), findsOneWidget);
    });
  });
}
