import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/utils/relative_time.dart';
import 'package:ohara/features/chat/domain/entities/scheduled_message_entity.dart';
import 'package:ohara/features/chat/presentation/providers/chat_provider.dart';

enum _Preset { inHour, tonight, tomorrowMorning, custom }

/// «جدولة الرسالة» — when should it go?
///
/// Opened by a long press on send, as on WhatsApp. Three one-tap times cover
/// almost every case («بعد ساعة», «الليلة», «غدًا صباحًا»); anything else is a
/// date and a time from the platform pickers.
abstract final class ScheduleMessageSheet {
  /// The earliest the server accepts, with a little room for the round trip.
  static const minimumLead = Duration(minutes: 1);

  /// The chosen instant, or null when she backed out (or picked a time
  /// already past, which she is told about).
  static Future<DateTime?> show(BuildContext context) async {
    final l10n = context.l10n;
    final now = DateTime.now();
    final tonight = DateTime(now.year, now.month, now.day, 20);
    final preset = await DsBottomSheet.choose<_Preset>(
      context,
      title: l10n.chatScheduleTitle,
      message: l10n.chatScheduleHint,
      choices: [
        DsSheetChoice(
          value: _Preset.inHour,
          label: l10n.chatScheduleInHour,
          icon: Icons.schedule_rounded,
        ),
        // "Tonight" only while there is still an evening to send it in.
        if (tonight.difference(now) > const Duration(minutes: 30))
          DsSheetChoice(
            value: _Preset.tonight,
            label: l10n.chatScheduleTonight,
            icon: Icons.nights_stay_outlined,
          ),
        DsSheetChoice(
          value: _Preset.tomorrowMorning,
          label: l10n.chatScheduleTomorrowMorning,
          icon: Icons.wb_twilight_rounded,
        ),
        DsSheetChoice(
          value: _Preset.custom,
          label: l10n.chatScheduleCustom,
          icon: Icons.edit_calendar_outlined,
        ),
      ],
    );
    if (preset == null || !context.mounted) return null;

    final DateTime? when = switch (preset) {
      _Preset.inHour => DateTime.now().add(const Duration(hours: 1)),
      _Preset.tonight => tonight,
      _Preset.tomorrowMorning => DateTime(now.year, now.month, now.day + 1, 9),
      _Preset.custom => await _pick(context),
    };
    if (when == null || !context.mounted) return null;
    if (when.difference(DateTime.now()) < minimumLead) {
      DsSnackbar.show(
        context,
        message: l10n.chatScheduleTooSoon,
        type: DsSnackbarType.warning,
      );
      return null;
    }
    return when;
  }

  static Future<DateTime?> _pick(BuildContext context) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = await showDatePicker(
      context: context,
      firstDate: today,
      // The server's ceiling: a year ahead.
      lastDate: today.add(const Duration(days: 364)),
      initialDate: today,
    );
    if (date == null || !context.mounted) return null;
    final soon = now.add(const Duration(minutes: 15));
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: soon.hour, minute: soon.minute),
    );
    if (time == null) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }
}

/// The strip above the composer while something is waiting to go: how many,
/// and when the next one leaves. A tap opens the list.
class ScheduledMessagesStrip extends StatelessWidget {
  const ScheduledMessagesStrip({
    super.key,
    required this.messages,
    required this.onTap,
  });

  /// Soonest first; never empty.
  final List<ScheduledMessageEntity> messages;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.dsColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        DsSpacing.md,
        DsSpacing.xs,
        DsSpacing.md,
        0,
      ),
      child: Material(
        color: colors.primaryContainer.withValues(alpha: 0.9),
        borderRadius: DsRadius.borderXxl,
        child: InkWell(
          onTap: onTap,
          borderRadius: DsRadius.borderXxl,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: DsSpacing.md,
              vertical: DsSpacing.sm,
            ),
            child: Row(
              children: [
                Icon(
                  Icons.schedule_send_rounded,
                  size: DsSizes.iconSm,
                  color: colors.primary,
                ),
                DsGaps.hSm,
                Expanded(
                  child: Text(
                    l10n.chatScheduledCount(messages.length),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.dsText.labelStrong.tint(colors.primary),
                  ),
                ),
                DsGaps.hSm,
                Flexible(
                  child: Text(
                    l10n.chatScheduledNext(
                      formatScheduleTime(l10n, messages.first.sendAt),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.dsText.caption.tint(colors.onSurfaceVariant),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: DsSizes.iconSm,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Every message she has waiting in this conversation, each with «أرسليها
/// الآن» and «إلغاء الجدولة». Watches the conversation's list, so a message
/// that goes out while it is open leaves it, and the sheet closes itself once
/// nothing is left.
class ScheduledMessagesSheet extends ConsumerWidget {
  const ScheduledMessagesSheet._(this.chatId);

  final String chatId;

  static Future<void> show(BuildContext context, {required String chatId}) {
    final l10n = context.l10n;
    return DsBottomSheet.showTitled<void>(
      context,
      title: l10n.chatScheduledSheetTitle,
      subtitle: l10n.chatScheduledSheetHint,
      child: ScheduledMessagesSheet._(chatId),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.dsColors;
    final items = ref.watch(scheduledMessagesNotifierProvider(chatId)).messages;
    final notifier = ref.read(
      scheduledMessagesNotifierProvider(chatId).notifier,
    );
    if (items.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Navigator.of(context).maybePop();
      });
      return const SizedBox.shrink();
    }

    void warn() => DsSnackbar.show(
      context,
      message: l10n.chatsActionFailed,
      type: DsSnackbarType.warning,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: DsSpacing.sm),
            child: Container(
              padding: const EdgeInsets.all(DsSpacing.md),
              decoration: BoxDecoration(
                color: colors.surfaceVariant.withValues(alpha: 0.6),
                borderRadius: DsRadius.borderXl,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.schedule_rounded,
                        size: DsSizes.iconXs,
                        color: colors.primary,
                      ),
                      DsGaps.hXs,
                      Text(
                        formatScheduleTime(l10n, item.sendAt),
                        style: context.dsText.captionStrong.tint(
                          colors.primary,
                        ),
                      ),
                    ],
                  ),
                  DsGaps.vXs,
                  Text(item.content, style: context.dsText.body),
                  DsGaps.vXs,
                  Wrap(
                    spacing: DsSpacing.sm,
                    children: [
                      TextButton.icon(
                        onPressed: () async {
                          final ok = await notifier.sendNow(item);
                          if (!ok && context.mounted) warn();
                        },
                        icon: const Icon(Icons.send_rounded),
                        label: Text(l10n.chatScheduledSendNow),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final ok = await notifier.cancel(item);
                          if (!context.mounted) return;
                          if (!ok) {
                            warn();
                            return;
                          }
                          DsSnackbar.show(
                            context,
                            message: l10n.chatScheduledCancelled,
                            type: DsSnackbarType.success,
                          );
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: colors.error,
                        ),
                        icon: const Icon(Icons.close_rounded),
                        label: Text(l10n.chatScheduledCancel),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
