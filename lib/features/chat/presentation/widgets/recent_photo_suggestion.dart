import 'package:flutter/material.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/features/chat/data/services/recent_photo_service.dart';

/// «ترسلين لقطة الشاشة؟» — the picture she took a moment ago, offered above
/// the composer with one tap to send it.
class RecentPhotoSuggestion extends StatelessWidget {
  const RecentPhotoSuggestion({
    super.key,
    required this.photo,
    required this.onSend,
    required this.onDismiss,
  });

  final RecentPhoto photo;
  final VoidCallback onSend;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.dsColors;
    return _Card(
      child: Row(
        children: [
          Semantics(
            image: true,
            label: photo.isScreenshot
                ? l10n.chatRecentScreenshotTitle
                : l10n.chatRecentPhotoTitle,
            child: ClipRRect(
              borderRadius: DsRadius.borderMd,
              child: Image.memory(
                photo.thumbnail,
                width: 56,
                height: 56,
                fit: BoxFit.cover,
                gaplessPlayback: true,
              ),
            ),
          ),
          DsGaps.hMd,
          Expanded(
            child: Text(
              photo.isScreenshot
                  ? l10n.chatRecentScreenshotTitle
                  : l10n.chatRecentPhotoTitle,
              style: context.dsText.labelStrong,
            ),
          ),
          DsGaps.hXs,
          TextButton.icon(
            onPressed: onSend,
            icon: const Icon(Icons.send_rounded, size: DsSizes.iconSm),
            label: Text(l10n.chatRecentPhotoSend),
          ),
          IconButton(
            tooltip: l10n.chatRecentPhotoDismiss,
            onPressed: onDismiss,
            icon: Icon(
              Icons.close_rounded,
              size: DsSizes.iconSm,
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// The one-time invitation to turn the suggestion on. Turning it on is the
/// only thing that asks for photo access; «ليس الآن» puts it away for good.
class RecentPhotoInvite extends StatelessWidget {
  const RecentPhotoInvite({
    super.key,
    required this.onEnable,
    required this.onDismiss,
  });

  final VoidCallback onEnable;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.dsColors;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.add_photo_alternate_outlined,
                size: DsSizes.iconSm,
                color: colors.primary,
              ),
              DsGaps.hSm,
              Expanded(
                child: Text(
                  l10n.chatRecentPhotoInviteTitle,
                  style: context.dsText.labelStrong,
                ),
              ),
            ],
          ),
          DsGaps.vXs,
          Text(
            l10n.chatRecentPhotoInviteBody,
            style: context.dsText.caption.tint(colors.onSurfaceVariant),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: onDismiss,
                child: Text(l10n.chatRecentPhotoDismiss),
              ),
              DsGaps.hXs,
              TextButton(
                onPressed: onEnable,
                child: Text(l10n.chatRecentPhotoInviteEnable),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        DsSpacing.md,
        DsSpacing.xs,
        DsSpacing.md,
        0,
      ),
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(
          DsSpacing.sm,
          DsSpacing.sm,
          DsSpacing.xs,
          DsSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: (isDark ? colors.surfaceElevated : colors.surface).withValues(
            alpha: 0.95,
          ),
          borderRadius: DsRadius.borderXxl,
          border: Border.all(color: colors.primary.withValues(alpha: 0.3)),
          boxShadow: context.shadowSoft,
        ),
        child: child,
      ),
    );
  }
}
