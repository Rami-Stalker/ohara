import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/utils/linkify.dart';
import 'package:url_launcher/url_launcher.dart';

/// A message's words with its links and phone numbers made tappable — a
/// boutique's «اتصلي على 0944 …» opens the dialler, a pasted link the
/// browser. Nothing is opened inside the app: a link from a stranger leaves
/// Ohara rather than borrowing its frame.
class LinkifiedText extends StatefulWidget {
  const LinkifiedText({
    super.key,
    required this.text,
    required this.style,
    required this.linkColor,
  });

  final String text;
  final TextStyle style;
  final Color linkColor;

  @override
  State<LinkifiedText> createState() => _LinkifiedTextState();
}

class _LinkifiedTextState extends State<LinkifiedText> {
  late List<LinkChunk> _chunks;
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void initState() {
    super.initState();
    _parse();
  }

  @override
  void didUpdateWidget(LinkifiedText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _parse();
  }

  void _parse() {
    _disposeRecognizers();
    _chunks = linkify(widget.text);
    for (final chunk in _chunks) {
      if (chunk.kind == LinkKind.text) continue;
      _recognizers.add(
        TapGestureRecognizer()..onTap = () => unawaited(_open(chunk.target!)),
      );
    }
  }

  Future<void> _open(Uri target) async {
    var opened = false;
    try {
      opened = await launchUrl(target, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) {
      DsSnackbar.show(
        context,
        message: context.l10n.chatLinkOpenFailed,
        type: DsSnackbarType.warning,
      );
    }
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Nothing to tap: an ordinary Text, as before.
    if (_recognizers.isEmpty) return Text(widget.text, style: widget.style);
    var next = 0;
    return Text.rich(
      TextSpan(
        style: widget.style,
        children: [
          for (final chunk in _chunks)
            if (chunk.kind == LinkKind.text)
              TextSpan(text: chunk.text)
            else
              TextSpan(
                text: chunk.text,
                recognizer: _recognizers[next++],
                style: widget.style
                    .tint(widget.linkColor)
                    .copyWith(
                      decoration: TextDecoration.underline,
                      decorationColor: widget.linkColor,
                    ),
              ),
        ],
      ),
    );
  }
}
