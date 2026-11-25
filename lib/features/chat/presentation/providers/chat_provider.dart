import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/chat/data/datasources/chat_remote_datasource.dart';
import 'package:ohara/features/chat/data/datasources/impl/chat_remote_datasource_impl.dart';
import 'package:ohara/features/chat/data/repositories/chat_repository_impl.dart';
import 'package:ohara/features/chat/data/services/chat_draft_store.dart';
import 'package:ohara/features/chat/data/services/chat_realtime_service.dart';
import 'package:ohara/features/chat/data/services/recent_photo_service.dart';
import 'package:ohara/features/chat/domain/repositories/chat_repository.dart';
import 'package:ohara/features/chat/domain/usecases/chat_commerce_usecases.dart';
import 'package:ohara/features/chat/domain/usecases/delete_message_usecase.dart';
import 'package:ohara/features/chat/domain/usecases/get_messages_usecase.dart';
import 'package:ohara/features/chat/domain/usecases/get_thread_usecase.dart';
import 'package:ohara/features/chat/domain/usecases/get_threads_usecase.dart';
import 'package:ohara/features/chat/domain/usecases/mark_chat_read_usecase.dart';
import 'package:ohara/features/chat/domain/usecases/mark_chat_unread_usecase.dart';
import 'package:ohara/features/chat/domain/usecases/pin_chat_usecase.dart';
import 'package:ohara/features/chat/domain/usecases/scheduled_message_usecases.dart';
import 'package:ohara/features/chat/domain/usecases/send_message_usecase.dart';
import 'package:ohara/features/chat/domain/usecases/start_conversation_usecase.dart';
import 'package:ohara/features/chat/presentation/providers/chat_drafts_notifier.dart';
import 'package:ohara/features/chat/presentation/providers/chat_notifier.dart';
import 'package:ohara/features/chat/presentation/providers/chat_state.dart';
import 'package:ohara/features/chat/presentation/providers/scheduled_messages_notifier.dart';

final chatRemoteDataSourceProvider = Provider<ChatRemoteDataSource>(
  (ref) => ChatRemoteDataSourceImpl(ref.watch(dioProvider)),
);

final chatRepositoryProvider = Provider<ChatRepository>(
  (ref) => ChatRepositoryImpl(remote: ref.watch(chatRemoteDataSourceProvider)),
);

final chatRealtimeServiceProvider = Provider<ChatRealtimeService>((ref) {
  final service = ChatRealtimeService(ref.watch(secureStorageProvider));
  // Back from the background: reconnect now instead of at whatever backoff
  // step the retries reached while the phone was asleep.
  final lifecycle = AppLifecycleListener(onResume: service.reconnectNow);
  ref.onDispose(() {
    lifecycle.dispose();
    service.disconnect();
  });
  return service;
});

final getThreadsUseCaseProvider = Provider(
  (ref) => GetThreadsUseCase(ref.watch(chatRepositoryProvider)),
);

final getThreadUseCaseProvider = Provider(
  (ref) => GetThreadUseCase(ref.watch(chatRepositoryProvider)),
);

final startConversationUseCaseProvider = Provider(
  (ref) => StartConversationUseCase(ref.watch(chatRepositoryProvider)),
);

final getMessagesUseCaseProvider = Provider(
  (ref) => GetMessagesUseCase(ref.watch(chatRepositoryProvider)),
);

final sendMessageUseCaseProvider = Provider(
  (ref) => SendMessageUseCase(ref.watch(chatRepositoryProvider)),
);

final deleteMessageUseCaseProvider = Provider(
  (ref) => DeleteMessageUseCase(ref.watch(chatRepositoryProvider)),
);

final markChatReadUseCaseProvider = Provider(
  (ref) => MarkChatReadUseCase(ref.watch(chatRepositoryProvider)),
);

final markChatUnreadUseCaseProvider = Provider(
  (ref) => MarkChatUnreadUseCase(ref.watch(chatRepositoryProvider)),
);

final pinChatUseCaseProvider = Provider(
  (ref) => PinChatUseCase(ref.watch(chatRepositoryProvider)),
);

final scheduledMessageUseCasesProvider = Provider(
  (ref) => ScheduledMessageUseCases(ref.watch(chatRepositoryProvider)),
);

/// The signed-in account's id — what decides which messages are hers.
final chatCurrentUserIdProvider = Provider<String?>(
  (ref) => ref.watch(authNotifierProvider.select((s) => s.user?.id)),
);

final chatNotifierProvider = StateNotifierProvider<ChatNotifier, ChatState>((
  ref,
) {
  return ChatNotifier(
    getThreadsUseCase: ref.watch(getThreadsUseCaseProvider),
    startConversationUseCase: ref.watch(startConversationUseCaseProvider),
    markChatReadUseCase: ref.watch(markChatReadUseCaseProvider),
    markChatUnreadUseCase: ref.watch(markChatUnreadUseCaseProvider),
    pinChatUseCase: ref.watch(pinChatUseCaseProvider),
    currentUserId: ref.watch(chatCurrentUserIdProvider),
  );
});

/// The conversation header, keyed by chat id. `autoDispose` so leaving a
/// conversation forgets it — the peer's presence is stale the moment she does.
final chatThreadNotifierProvider = StateNotifierProvider.autoDispose
    .family<ChatThreadNotifier, ChatThreadState, String>(
      (ref, chatId) => ChatThreadNotifier(
        getThreadUseCase: ref.watch(getThreadUseCaseProvider),
      )..load(chatId),
    );

/// One conversation's messages, keyed by chat id — see [ChatMessagesNotifier]
/// for why it is no longer one instance shared by every conversation.
/// `autoDispose`: leaving the conversation (and its media gallery) forgets it.
final chatMessagesNotifierProvider = StateNotifierProvider.autoDispose
    .family<ChatMessagesNotifier, ChatMessagesState, String>((ref, chatId) {
      return ChatMessagesNotifier(
        chatId: chatId,
        getMessagesUseCase: ref.watch(getMessagesUseCaseProvider),
        sendMessageUseCase: ref.watch(sendMessageUseCaseProvider),
        markChatReadUseCase: ref.watch(markChatReadUseCaseProvider),
        deleteMessageUseCase: ref.watch(deleteMessageUseCaseProvider),
        currentUserId: ref.watch(chatCurrentUserIdProvider),
      );
    });

/// «جدولة الرسالة» — what she has waiting in one conversation.
final scheduledMessagesNotifierProvider = StateNotifierProvider.autoDispose
    .family<ScheduledMessagesNotifier, ScheduledMessagesState, String>(
      (ref, chatId) => ScheduledMessagesNotifier(
        chatId: chatId,
        useCases: ref.watch(scheduledMessageUseCasesProvider),
      )..load(),
    );

/// «أرسلي الصورة التي التقطتِها للتو؟» — reads the gallery only once she has
/// turned it on.
final recentPhotoServiceProvider = Provider<RecentPhotoService>(
  (ref) => RecentPhotoService(),
);

/// «مسودة» — her unsent words per conversation, for the signed-in account.
final chatDraftsProvider =
    StateNotifierProvider<ChatDraftsNotifier, Map<String, String>>(
      (ref) => ChatDraftsNotifier(
        store: const ChatDraftStore(),
        userId: ref.watch(chatCurrentUserIdProvider),
      ),
    );

final sendChatOfferUseCaseProvider = Provider(
  (ref) => SendChatOfferUseCase(ref.watch(chatRepositoryProvider)),
);

final chatAutoReplyUseCasesProvider = Provider(
  (ref) => ChatAutoReplyUseCases(ref.watch(chatRepositoryProvider)),
);
