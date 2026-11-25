import 'dart:async';

import 'package:flutter_riverpod/legacy.dart';

import 'package:ohara/features/chat/data/services/chat_draft_store.dart';

/// Her unsent words in each conversation, by chat id — «مسودة».
///
/// Restored into the composer when she comes back to a conversation, and
/// shown in the inbox in place of the last message so she sees what she left
/// unfinished. Written to the phone shortly after she stops typing.
class ChatDraftsNotifier extends StateNotifier<Map<String, String>> {
  ChatDraftsNotifier({required ChatDraftStore store, required String? userId})
    : _store = store,
      _userId = userId,
      super(const {}) {
    unawaited(_load());
  }

  final ChatDraftStore _store;
  final String? _userId;
  Timer? _persist;

  /// Drafts longer than this are cut: a draft is a sentence, not a document.
  static const maxLength = 5000;

  Future<void> _load() async {
    final userId = _userId;
    if (userId == null) return;
    final loaded = await _store.load(userId);
    if (!mounted || loaded.isEmpty) return;
    // Anything typed before the load finished wins over the stored copy.
    state = {...loaded, ...state};
  }

  String? draftOf(String chatId) => state[chatId];

  void set(String chatId, String text) {
    final trimmed = text.trim().isEmpty
        ? ''
        : (text.length > maxLength ? text.substring(0, maxLength) : text);
    if ((state[chatId] ?? '') == trimmed) return;
    final next = {...state};
    if (trimmed.isEmpty) {
      next.remove(chatId);
    } else {
      next[chatId] = trimmed;
    }
    state = next;
    _schedulePersist();
  }

  void clear(String chatId) => set(chatId, '');

  void _schedulePersist() {
    final userId = _userId;
    if (userId == null) return;
    _persist?.cancel();
    _persist = Timer(const Duration(milliseconds: 600), () {
      unawaited(_store.save(userId, state));
    });
  }

  @override
  void dispose() {
    // Whatever is pending goes to disk now rather than being lost.
    if (_persist?.isActive ?? false) {
      _persist!.cancel();
      final userId = _userId;
      if (userId != null) unawaited(_store.save(userId, state));
    }
    super.dispose();
  }
}
