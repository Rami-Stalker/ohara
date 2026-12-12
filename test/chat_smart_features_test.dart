// Smart replies, tappable links and numbers, pinned conversations, and
// drafts — the chat's "smart" layer.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/errors/failure.dart';
import 'package:ohara/core/result/result.dart';
import 'package:ohara/core/utils/linkify.dart';
import 'package:ohara/features/chat/data/services/chat_draft_store.dart';
import 'package:ohara/features/chat/domain/entities/chat_thread_entity.dart';
import 'package:ohara/features/chat/domain/repositories/chat_repository.dart';
import 'package:ohara/features/chat/domain/services/smart_reply_engine.dart';
import 'package:ohara/features/chat/domain/usecases/get_threads_usecase.dart';
import 'package:ohara/features/chat/domain/usecases/pin_chat_usecase.dart';
import 'package:ohara/features/chat/domain/usecases/start_conversation_usecase.dart';
import 'package:ohara/features/chat/presentation/providers/chat_drafts_notifier.dart';
import 'package:ohara/features/chat/presentation/providers/chat_notifier.dart';
import 'package:ohara/features/chat/presentation/providers/chat_state.dart';
import 'package:ohara/features/chat/presentation/widgets/chat_input.dart';
import 'package:ohara/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

ChatThreadEntity _thread(String id, {DateTime? pinnedAt, int unread = 0}) =>
    ChatThreadEntity(
      id: id,
      title: id,
      avatarUrl: '',
      lastMessage: 'hi',
      unreadCount: unread,
      updatedAt: DateTime(2026, 11, 25),
      pinnedAt: pinnedAt,
    );

class _Repo implements ChatRepository {
  _Repo(this.threads);
  final List<ChatThreadEntity> threads;
  bool refuse = false;

  @override
  Future<Result<List<ChatThreadEntity>>> getThreads({String? query}) async =>
      Success(threads);

  @override
  Future<Result<DateTime?>> setPinned(
    String chatId, {
    required bool pinned,
  }) async {
    if (refuse) return const Error(ServerFailure('مرفوض'));
    return Success(pinned ? DateTime(2026, 11, 25, 12) : null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Future.value(const Error<Never>(ServerFailure('not used in this test')));
}

void main() {
  group('smart replies', () {
    List<SmartReply> seller(String text) =>
        SmartReplyEngine.suggest(text, asSeller: true);
    List<SmartReply> buyer(String text) =>
        SmartReplyEngine.suggest(text, asSeller: false);

    test('a customer asking about stock gets stock answers', () {
      expect(seller('مرحبا، الفستان متوفر؟'), [
        SmartReply.sellerAvailableYes,
        SmartReply.sellerAvailableCheck,
        SmartReply.sellerAvailableNo,
      ]);
    });

    test('price, size, delivery and order questions are recognised', () {
      expect(seller('قديش سعرها؟'), contains(SmartReply.sellerPriceOnPage));
      expect(
        seller('شو المقاسات المتوفرة'),
        contains(SmartReply.sellerSizeAsk),
      );
      expect(
        seller('بتوصلو على حلب؟'),
        contains(SmartReply.sellerDeliveryWhere),
      );
      expect(seller('وين طلبي'), [SmartReply.sellerOrderCheck]);
      expect(
        seller('how much is the price?'),
        contains(SmartReply.sellerPriceOnPage),
      );
    });

    test('a greeting counts only where a message opens', () {
      expect(
        buyer('طلبكِ جاهز للشحن غداً صباحاً'),
        isNot(contains(SmartReply.buyerGreeting)),
      );
      expect(buyer('صباح الخير'), [SmartReply.buyerGreeting]);
    });

    test('«كم» is not found inside «لكم»', () {
      expect(seller('شكرا لكم'), [SmartReply.sellerWelcome]);
    });

    test('diacritics and letter forms do not matter', () {
      expect(seller('مُتَوَفِّرَة؟'), contains(SmartReply.sellerAvailableYes));
      expect(seller('أهلاً'), [SmartReply.sellerGreeting]);
    });

    test('a shop asking her something offers yes and no', () {
      expect(
        buyer('بدك ياه باللون الأسود؟'),
        containsAll([SmartReply.buyerYes, SmartReply.buyerNo]),
      );
    });

    test('never more than three, never for nothing', () {
      expect(
        seller('مرحبا، متوفر؟ وقديش سعره وكم المقاس والتوصيل؟').length,
        lessThanOrEqualTo(SmartReplyEngine.maxSuggestions),
      );
      expect(seller('   '), isEmpty);
    });
  });

  group('links and numbers in a message', () {
    test('a phone number becomes a tel: link', () {
      final chunks = linkify('اتصلي على 0944 123 456 لو سمحتِ');
      final phone = chunks.singleWhere((c) => c.kind == LinkKind.phone);
      expect(phone.text, '0944 123 456');
      expect(phone.target.toString(), 'tel:0944123456');
    });

    test('Arabic-Indic digits and international form are dialable', () {
      expect(
        linkify('رقمي ٠٩٤٤١٢٣٤٥٦').last.target.toString(),
        'tel:0944123456',
      );
      expect(
        linkify('+963 944 123 456').single.target.toString(),
        'tel:+963944123456',
      );
    });

    test('a link loses the sentence punctuation after it', () {
      final chunks = linkify('شوفي www.ohara.shop/p/12.');
      final url = chunks.singleWhere((c) => c.kind == LinkKind.url);
      expect(url.text, 'www.ohara.shop/p/12');
      expect(url.target.toString(), 'https://www.ohara.shop/p/12');
      expect(chunks.last.text, '.');
    });

    test('dates, prices and order numbers stay plain text', () {
      final chunks = linkify(
        'طلبك REEM-20261124-0042 بتاريخ 2026-11-24 بسعر 15000000',
      );
      expect(chunks, hasLength(1));
      expect(chunks.single.kind, LinkKind.text);
    });

    test('the text survives the split intact', () {
      const input = 'a 0944123456 b https://x.co c';
      expect(linkify(input).map((c) => c.text).join(), input);
    });
  });

  group('pinned conversations', () {
    test('lead the inbox, newest pin first, whatever moved since', () {
      final state = ChatState(
        threads: [
          _thread('a'),
          _thread('b', pinnedAt: DateTime(2026, 11, 1)),
          _thread('c'),
          _thread('d', pinnedAt: DateTime(2026, 11, 20)),
        ],
      );
      expect(state.visibleThreads.map((t) => t.id), ['d', 'b', 'a', 'c']);
      expect(state.pinnedCount, 2);
    });

    test('pinning is drawn at once and kept', () async {
      final repo = _Repo([_thread('a'), _thread('b')]);
      final inbox = ChatNotifier(
        getThreadsUseCase: GetThreadsUseCase(repo),
        startConversationUseCase: StartConversationUseCase(repo),
        pinChatUseCase: PinChatUseCase(repo),
      );
      await inbox.load();
      expect(await inbox.setPinned('b', pinned: true), isNull);
      expect(inbox.state.visibleThreads.first.id, 'b');
      expect(await inbox.setPinned('b', pinned: false), isNull);
      expect(inbox.state.visibleThreads.first.id, 'a');
    });

    test('a refusal puts it back and says why', () async {
      final repo = _Repo([_thread('a'), _thread('b')])..refuse = true;
      final inbox = ChatNotifier(
        getThreadsUseCase: GetThreadsUseCase(repo),
        startConversationUseCase: StartConversationUseCase(repo),
        pinChatUseCase: PinChatUseCase(repo),
      );
      await inbox.load();
      expect(await inbox.setPinned('b', pinned: true), 'مرفوض');
      expect(inbox.state.pinnedCount, 0);
    });

    test('a fourth pin is refused without asking the server', () async {
      final at = DateTime(2026, 11, 1);
      final repo = _Repo([
        _thread('a', pinnedAt: at),
        _thread('b', pinnedAt: at),
        _thread('c', pinnedAt: at),
        _thread('d'),
      ]);
      final inbox = ChatNotifier(
        getThreadsUseCase: GetThreadsUseCase(repo),
        startConversationUseCase: StartConversationUseCase(repo),
        pinChatUseCase: PinChatUseCase(repo),
      );
      await inbox.load();
      expect(await inbox.setPinned('d', pinned: true), '');
      expect(inbox.state.pinnedCount, 3);
    });
  });

  group('drafts', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('are kept per conversation, and cleared by an empty field', () async {
      final drafts = ChatDraftsNotifier(
        store: const ChatDraftStore(),
        userId: 'u1',
      );
      drafts.set('a', 'بدي اسأل عن');
      drafts.set('b', '   ');
      expect(drafts.state, {'a': 'بدي اسأل عن'});
      drafts.clear('a');
      expect(drafts.state, isEmpty);
      drafts.dispose();
    });

    test('survive a restart, and stay with their account', () async {
      const store = ChatDraftStore();
      await store.save('u1', {'a': 'مسودة'});
      expect(await store.load('u1'), {'a': 'مسودة'});
      expect(await store.load('u2'), isEmpty);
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

    testWidgets('a suggestion fills the field and is not sent', (tester) async {
      final sent = <String>[];
      await tester.pumpWidget(
        host(ChatInput(onSend: sent.add, suggestions: const ['إي، متوفرة'])),
      );
      await tester.tap(find.text('إي، متوفرة'));
      await tester.pump();
      expect(sent, isEmpty);
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.controller.text, 'إي، متوفرة');
      // The chips step aside once there are words in the field. (The tray
      // behind «+» scrolls too, so look for the chip, not any scroller.)
      expect(
        find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.text('إي، متوفرة'),
        ),
        findsNothing,
      );
    });

    testWidgets('a draft is restored and every edit reported', (tester) async {
      final changes = <String>[];
      await tester.pumpWidget(
        host(
          ChatInput(
            onSend: (_) {},
            initialText: 'نصف رسالة',
            onChanged: changes.add,
          ),
        ),
      );
      expect(find.text('نصف رسالة'), findsOneWidget);
      // Restoring it is not an edit.
      expect(changes, isEmpty);
      await tester.enterText(find.byType(EditableText), 'رسالة كاملة');
      expect(changes.last, 'رسالة كاملة');
    });
  });
}
