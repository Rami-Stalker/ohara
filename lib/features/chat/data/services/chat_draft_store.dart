import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Unsent words, per conversation, kept on this phone — «مسودة».
///
/// Local only, and keyed by account so two people sharing a phone never see
/// each other's half-written messages. Never sent to the server: a draft is
/// hers until she presses send.
class ChatDraftStore {
  const ChatDraftStore();

  static String _key(String userId) => 'chat.drafts.$userId';

  Future<Map<String, String>> load(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(userId));
      if (raw == null) return const {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      return {
        for (final entry in decoded.entries)
          if (entry.key is String && entry.value is String)
            entry.key as String: entry.value as String,
      };
    } catch (_) {
      // A corrupt or unreadable store costs her drafts, not the chat.
      return const {};
    }
  }

  Future<void> save(String userId, Map<String, String> drafts) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (drafts.isEmpty) {
        await prefs.remove(_key(userId));
      } else {
        await prefs.setString(_key(userId), jsonEncode(drafts));
      }
    } catch (_) {
      // Best effort: the draft is still in memory for this session.
    }
  }
}
