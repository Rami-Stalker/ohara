import 'package:ohara/core/utils/arabic_numerals.dart';

/// What a run of message text is.
enum LinkKind { text, url, phone }

/// One run of a message: plain words, or something to tap.
class LinkChunk {
  const LinkChunk(this.text, this.kind, [this.target]);

  final String text;
  final LinkKind kind;

  /// The URI a tap opens: `https://…` or `tel:…`. Null for plain text.
  final Uri? target;

  @override
  String toString() => '$kind($text)';
}

final _pattern = RegExp(
  // A web address, with or without a scheme.
  r'((?:https?://|www\.)[^\s<>"]+)'
  // Or a phone number: an optional +, then 8–15 digits (Western or
  // Arabic-Indic), with spaces or dashes between groups.
  // Not glued to a word or a code before it («REEM-20261124» is an order).
  r'|((?<![\w\-/.])(?:\+|00)?[0-9٠-٩](?:[0-9٠-٩\s-]{6,18})[0-9٠-٩])',
  caseSensitive: false,
);

/// Splits [input] into plain text, links and phone numbers, so a boutique's
/// «اتصلي على 0944 123 456» or a pasted link can be tapped.
List<LinkChunk> linkify(String input) {
  final chunks = <LinkChunk>[];
  var cursor = 0;
  for (final match in _pattern.allMatches(input)) {
    var raw = match.group(0)!;
    var end = match.end;
    LinkChunk? chunk;
    if (match.group(1) != null) {
      // A sentence's full stop or closing bracket is not part of the link.
      final trimmed = raw.replaceFirst(RegExp(r'[.,;:!?؟،)\]]+$'), '');
      end -= raw.length - trimmed.length;
      raw = trimmed;
      final href = raw.toLowerCase().startsWith('www.') ? 'https://$raw' : raw;
      final uri = Uri.tryParse(href);
      if (uri != null && uri.host.contains('.')) {
        chunk = LinkChunk(raw, LinkKind.url, uri);
      }
    } else {
      final digits = toWesternDigits(raw).replaceAll(RegExp(r'[\s-]'), '');
      final count = digits.replaceAll('+', '').length;
      // International (+963…, 00963…) or a local number, which here always
      // starts with 0 (09… mobiles, 011… landlines). A date, a price or an
      // order number starts with anything else.
      final dialable = digits.startsWith('+') || digits.startsWith('0');
      if (dialable && count >= 8 && count <= 15) {
        chunk = LinkChunk(
          raw,
          LinkKind.phone,
          Uri(scheme: 'tel', path: digits),
        );
      }
    }
    if (chunk == null) continue;
    if (match.start > cursor) {
      chunks.add(
        LinkChunk(input.substring(cursor, match.start), LinkKind.text),
      );
    }
    chunks.add(chunk);
    cursor = end;
  }
  if (cursor < input.length) {
    chunks.add(LinkChunk(input.substring(cursor), LinkKind.text));
  }
  return chunks;
}
