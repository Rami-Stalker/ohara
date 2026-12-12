import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/platform/app_haptics.dart';

class ChatInput extends StatefulWidget {
  const ChatInput({
    super.key,
    required this.onSend,
    this.onTyping,
    this.onImage,
    this.onVoice,
    this.onProduct,
    this.onOrder,
    this.onQuickReply,
    this.onOffer,
    this.onSchedule,
    this.initialText,
    this.onChanged,
    this.suggestions = const [],
    this.isSending = false,
  });

  final ValueChanged<String> onSend;
  final ValueChanged<bool>? onTyping;
  final VoidCallback? onImage;
  final VoidCallback? onVoice;

  /// «أرسلي قطعة» and «أرسلي طلب». Null draws the action as unavailable.
  final VoidCallback? onProduct;
  final VoidCallback? onOrder;

  /// The shop side's ready replies: resolves to the text to put in the field,
  /// or null when she backed out. Null hides the action — a customer has none.
  final Future<String?> Function()? onQuickReply;

  /// «عرض خاص» — the shop side sends a private discount. Null hides it.
  final VoidCallback? onOffer;

  /// «جدولة الرسالة» — a long press on send, as on WhatsApp. Resolves to
  /// whether it was scheduled; only then is the field cleared. Null leaves the
  /// long press doing nothing.
  final Future<bool> Function(String text)? onSchedule;

  /// «مسودة» — what she left unsent here last time. Put in the field when it
  /// arrives, unless she has already started typing something else.
  final String? initialText;

  /// Every change to the field, for keeping the draft.
  final ValueChanged<String>? onChanged;

  /// «ردود مقترحة» — offered above the field while it is empty. A tap puts
  /// the words in the field; it never sends them.
  final List<String> suggestions;
  final bool isSending;

  @override
  State<ChatInput> createState() => _ChatInputState();
}

class _ChatInputState extends State<ChatInput>
    with SingleTickerProviderStateMixin {
  late AnimationController controller;
  final textController = TextEditingController();
  Timer? typingTimer;
  bool expanded = false;
  bool typing = false;

  /// Whether the field holds anything to send. Tracked so the button can be
  /// a microphone while it is empty and a send arrow once it is not.
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
    );
    _restore(widget.initialText);
    textController.addListener(() {
      final hasText = textController.text.trim().isNotEmpty;
      if (hasText != _hasText) setState(() => _hasText = hasText);
      if (textController.text != _lastReported) {
        _lastReported = textController.text;
        widget.onChanged?.call(textController.text);
      }
    });
  }

  /// What [widget.onChanged] was last told, so restoring a draft or a
  /// cursor move is not reported as an edit.
  String _lastReported = '';

  @override
  void didUpdateWidget(ChatInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Drafts load from disk; one that arrives after the field was built is
    // still restored — as long as she has not typed anything meanwhile.
    if (oldWidget.initialText != widget.initialText &&
        textController.text.isEmpty) {
      _restore(widget.initialText);
    }
  }

  void _restore(String? text) {
    if (text == null || text.isEmpty) return;
    _lastReported = text;
    textController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _hasText = text.trim().isNotEmpty;
  }

  /// A suggestion tapped: into the field, ready to edit or send.
  void _useSuggestion(String text) {
    AppHaptics.selection();
    textController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    handleTyping(text);
  }

  @override
  void dispose() {
    typingTimer?.cancel();
    textController.dispose();
    controller.dispose();
    super.dispose();
  }

  void toggle() {
    setState(() => expanded = !expanded);
    expanded ? controller.forward() : controller.reverse();
  }

  /// [action], after folding the tray away; null stays null.
  VoidCallback? _closing(VoidCallback? action) {
    if (action == null) return null;
    return () {
      if (expanded) toggle();
      action();
    };
  }

  /// Puts a ready reply where she is typing — in place of a selection, at the
  /// cursor, or after what she has written — and never sends it: she reads it
  /// as her customer will before it goes.
  Future<void> _quickReply() async {
    if (expanded) toggle();
    final text = await widget.onQuickReply?.call();
    if (text == null || text.isEmpty || !mounted) return;
    final value = textController.value;
    final selection = value.selection;
    final String next;
    final int caret;
    if (selection.isValid) {
      // Never glued to the word before it.
      final before = value.text.substring(0, selection.start);
      final insert = before.isEmpty || before.trimRight() != before
          ? text
          : ' $text';
      next = value.text.replaceRange(selection.start, selection.end, insert);
      caret = selection.start + insert.length;
    } else {
      final lead = value.text.trim().isEmpty
          ? ''
          : '${value.text.trimRight()} ';
      next = '$lead$text';
      caret = next.length;
    }
    textController.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: caret),
    );
    handleTyping(next);
  }

  void send() {
    final text = textController.text.trim();
    if (text.isEmpty || widget.isSending) return;
    textController.clear();
    setTyping(false);
    widget.onSend(text);
  }

  /// Long press on send: hand the words to the scheduler instead.
  Future<void> schedule() async {
    final onSchedule = widget.onSchedule;
    final text = textController.text.trim();
    if (onSchedule == null || text.isEmpty || widget.isSending) return;
    AppHaptics.longPress();
    // Not "typing" while she picks a time in a sheet.
    typingTimer?.cancel();
    setTyping(false);
    final scheduled = await onSchedule(text);
    // Cleared only if what is in the field is still what was scheduled.
    if (scheduled && mounted && textController.text.trim() == text) {
      textController.clear();
    }
  }

  /// When "typing" was last said to the other side.
  DateTime? typingSentAt;

  void handleTyping(String value) {
    typingTimer?.cancel();
    if (value.trim().isEmpty) {
      setTyping(false);
      return;
    }
    setTyping(true);
    // Said again every few seconds while she keeps typing: the other side
    // drops "typing…" after a few seconds of silence, so a phone that went
    // offline mid-sentence cannot leave it up for ever.
    final last = typingSentAt;
    if (last != null && DateTime.now().difference(last) > _typingRenewal) {
      typingSentAt = DateTime.now();
      widget.onTyping?.call(true);
    }
    typingTimer = Timer(const Duration(seconds: 2), () => setTyping(false));
  }

  static const _typingRenewal = Duration(seconds: 3);

  void setTyping(bool value) {
    if (typing == value) return;
    typing = value;
    typingSentAt = value ? DateTime.now() : null;
    widget.onTyping?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // With nothing typed the button records a voice note — the one tap a
    // question asked aloud should cost; once there are words it sends them.
    final voiceMode = !_hasText && widget.onVoice != null && !widget.isSending;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        DsSpacing.md,
        DsSpacing.xs,
        DsSpacing.md,
        DsSpacing.sm + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_hasText && !expanded && widget.suggestions.isNotEmpty)
            _SmartReplies(
              suggestions: widget.suggestions,
              onPick: _useSuggestion,
            ),
          Container(
            padding: const EdgeInsets.all(DsSpacing.xs),
            decoration: BoxDecoration(
              // A floating capsule, solid enough to read on: no blur behind it,
              // which over a moving ground would be a full repaint every frame.
              color: (isDark ? colors.surfaceElevated : colors.surface)
                  .withValues(alpha: 0.95),
              borderRadius: DsRadius.borderXxxl,
              border: Border.all(color: colors.border.withValues(alpha: 0.7)),
              boxShadow: context.shadowSoft,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizeTransition(
                  sizeFactor: CurvedAnimation(
                    parent: controller,
                    curve: DsMotion.gentle,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      DsSpacing.xs,
                      DsSpacing.sm,
                      DsSpacing.xs,
                      DsSpacing.md,
                    ),
                    // Six actions do not fit a phone's width with their labels:
                    // a squeezed Row overlapped them. Fixed-width cells in a
                    // sideways scroll keep each one tidy and reachable.
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Each closes the tray before it opens its own sheet.
                          // The seller's own tools first: they are why she opens it.
                          if (widget.onQuickReply != null)
                            _action(
                              context,
                              Icons.bolt_rounded,
                              context.l10n.quickRepliesTitle,
                              _quickReply,
                            ),
                          if (widget.onOffer != null)
                            _action(
                              context,
                              Icons.local_offer_rounded,
                              context.l10n.chatOfferAction,
                              _closing(widget.onOffer),
                            ),
                          _action(
                            context,
                            Icons.photo_rounded,
                            context.l10n.mediaImage,
                            _closing(widget.onImage),
                          ),
                          _action(
                            context,
                            Icons.mic_rounded,
                            context.l10n.chatVoice,
                            _closing(widget.onVoice),
                          ),
                          _action(
                            context,
                            Icons.shopping_bag_rounded,
                            context.l10n.chatProduct,
                            _closing(widget.onProduct),
                          ),
                          _action(
                            context,
                            Icons.receipt_long_rounded,
                            context.l10n.chatOrder,
                            _closing(widget.onOrder),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Tooltip(
                      message: context.l10n.chatAttachments,
                      child: GestureDetector(
                        onTap: toggle,
                        child: AnimatedContainer(
                          duration: DsMotion.moderate,
                          width: DsSizes.controlLg,
                          height: DsSizes.controlLg,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: expanded
                                ? colors.primaryContainer
                                : colors.surfaceVariant,
                          ),
                          child: AnimatedRotation(
                            turns: expanded ? .125 : 0,
                            duration: DsMotion.normal,
                            child: Icon(
                              Icons.add_rounded,
                              color: colors.primary,
                              size: DsSizes.iconMd,
                            ),
                          ),
                        ),
                      ),
                    ),
                    DsGaps.hXs,
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: DsSpacing.xs,
                        ),
                        child: DsComposerField(
                          controller: textController,
                          hint: context.l10n.chatWriteMessage,
                          // The capsule around it is the field's chrome.
                          shape: DsComposerShape.bare,
                          maxLength: 5000,
                          onChanged: handleTyping,
                          onSubmitted: (_) => send(),
                        ),
                      ),
                    ),
                    DsGaps.hXs,
                    Tooltip(
                      message: voiceMode
                          ? context.l10n.chatVoice
                          : context.l10n.send,
                      // The long press belongs to scheduling, not to the tooltip.
                      triggerMode: !voiceMode && widget.onSchedule != null
                          ? TooltipTriggerMode.manual
                          : null,
                      child: Semantics(
                        onLongPressHint: voiceMode || widget.onSchedule == null
                            ? null
                            : context.l10n.chatScheduleHoldHint,
                        child: GestureDetector(
                          onTap: voiceMode ? widget.onVoice : send,
                          onLongPress: voiceMode || widget.onSchedule == null
                              ? null
                              : () => unawaited(schedule()),
                          child: Container(
                            width: DsSizes.controlLg,
                            height: DsSizes.controlLg,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: context.primaryGradient,
                              boxShadow: context.glowShadow(
                                colors.primary,
                                blur: 12,
                                alpha: 0.3,
                              ),
                            ),
                            child: widget.isSending
                                ? const Center(
                                    child: DsLoadingIndicator.inline(
                                      color: DsColors.onMedia,
                                    ),
                                  )
                                : AnimatedSwitcher(
                                    duration: DsMotion.normal,
                                    transitionBuilder: (child, animation) =>
                                        ScaleTransition(
                                          scale: animation,
                                          child: child,
                                        ),
                                    child: Icon(
                                      voiceMode
                                          ? Icons.mic_rounded
                                          : Icons.send_rounded,
                                      key: ValueKey(voiceMode),
                                      color: DsColors.onMedia,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// A null [onTap] draws the action as unavailable rather than as a button
  /// that quietly does nothing when pressed — which is what Product and Order
  /// were, and what a tap on them is still worth telling her about honestly.
  Widget _action(
    BuildContext context,
    IconData icon,
    String title,
    VoidCallback? onTap,
  ) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: title,
      child: Opacity(
        opacity: enabled ? 1 : 0.4,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            width: 76,
            child: Column(
              children: [
                Container(
                  width: DsSizes.fabSize,
                  height: DsSizes.fabSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        context.dsColors.primaryContainer,
                        context.dsColors.secondaryContainer,
                      ],
                    ),
                    boxShadow: context.shadowXs,
                  ),
                  child: Icon(icon, color: context.dsColors.primary),
                ),
                DsGaps.vXs,
                Text(
                  title,
                  style: context.dsText.labelStrong,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// «ردود مقترحة» — a row of chips above the composer.
class _SmartReplies extends StatelessWidget {
  const _SmartReplies({required this.suggestions, required this.onPick});

  final List<String> suggestions;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: context.l10n.chatSmartRepliesLabel,
      child: Padding(
        padding: const EdgeInsets.only(bottom: DsSpacing.xs),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final text in suggestions)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: DsSpacing.xs),
                  child: DsChip(
                    label: text,
                    icon: Icons.auto_awesome_rounded,
                    onTap: () => onPick(text),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
