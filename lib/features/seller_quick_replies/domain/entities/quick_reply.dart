import 'package:equatable/equatable.dart';

/// A reply a shop keeps ready for the questions customers ask every day.
class QuickReply extends Equatable {
  const QuickReply({
    required this.id,
    required this.title,
    required this.body,
    this.usageCount = 0,
  });

  factory QuickReply.fromJson(Map<String, dynamic> json) => QuickReply(
    id: '${json['id'] ?? ''}',
    title: '${json['title'] ?? ''}',
    body: '${json['body'] ?? ''}',
    usageCount: (json['usage_count'] as num?)?.toInt() ?? 0,
  );

  /// The most a shop keeps; past this a list is a search.
  static const limit = 30;
  static const maxTitle = 40;
  static const maxBody = 1000;

  /// Where the customer's first name goes. Both spellings are honoured, so a
  /// reply written in either language fills the same way.
  static const nameTokens = ['{الاسم}', '{name}'];

  /// The token as she would write it in her app's language.
  static String tokenFor(String languageCode) =>
      languageCode == 'ar' ? nameTokens[0] : nameTokens[1];

  final String id;
  final String title;
  final String body;
  final int usageCount;

  /// [body] with the customer's first name in place of the name token. With
  /// no name to hand the token goes, with the space or comma it leaned on,
  /// rather than reaching her customer as «{الاسم}».
  String fill(String? customerName) {
    final first = customerName?.trim().split(RegExp(r'\s+')).first ?? '';
    var text = body;
    for (final token in nameTokens) {
      text = first.isEmpty
          ? text.replaceAll(RegExp(' ?${RegExp.escape(token)}[،,]?'), '')
          : text.replaceAll(token, first);
    }
    return text.trim();
  }

  @override
  List<Object?> get props => [id, title, body, usageCount];
}
