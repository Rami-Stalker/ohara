import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/shared/entities/user.dart';
import 'package:ohara/features/auth/presentation/widgets/auth_prompt_sheet.dart';

/// Her card at the head of the settings list: the brand board's profile card.
///
/// Rose blossom ground with satin at its foot; her name and what she is on
/// Ohara on the start side, her photograph in a champagne-to-rose ring on the
/// end side with the blossoms peeking around it, and one pill: edit her
/// profile, or, for a guest, sign in.
class SettingsProfileCard extends ConsumerWidget {
  const SettingsProfileCard({super.key, required this.user});

  /// Null for a guest.
  final User? user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final palette = OharaCardPalette.of(context, OharaCardStyle.blossom);
    final user = this.user;
    final signedIn = user != null;

    Future<void> act() async {
      if (signedIn) {
        unawaited(context.push(RoutePaths.editProfile));
        return;
      }
      await requireAuthenticatedUser(
        context,
        ref,
        title: l10n.signIn,
        message: l10n.signInToManageSecurely,
        from: RoutePaths.settings,
      );
    }

    return OharaDecorativeCard(
      style: OharaCardStyle.blossom,
      padding: const EdgeInsets.all(DsSpacing.lg),
      semanticLabel: user?.name ?? l10n.guestShopper,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        user?.name ?? l10n.guestShopper,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.dsText.cardTitle.bold.tint(
                          palette.accentDeep,
                        ),
                      ),
                    ),
                    if (user?.isVerified ?? false) ...[
                      DsGaps.hXs,
                      const Icon(
                        Icons.workspace_premium_rounded,
                        size: DsSizes.iconSm,
                        color: DsColors.gold400,
                      ),
                    ],
                  ],
                ),
                DsGaps.vXxs,
                Text(
                  !signedIn
                      ? l10n.browsingWithoutAccount
                      : user.isSeller
                      ? l10n.roleSeller
                      : l10n.roleBuyer,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.dsText.body.tint(palette.inkSoft),
                ),
                DsGaps.vSm,
                // A thread under the name, fading out toward the end.
                Container(
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: AlignmentDirectional.centerStart,
                      end: AlignmentDirectional.centerEnd,
                      colors: [palette.line, palette.line.withValues(alpha: 0)],
                    ),
                  ),
                ),
                DsGaps.vMd,
                DsButton(
                  label: signedIn ? l10n.editProfile : l10n.signIn,
                  icon: signedIn ? Icons.edit_outlined : Icons.login_rounded,
                  variant: DsButtonVariant.secondary,
                  size: DsButtonSize.sm,
                  isExpanded: false,
                  onPressed: act,
                ),
              ],
            ),
          ),
          DsGaps.hMd,
          // Her photograph in a champagne-to-rose ring.
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [DsColors.gold200, DsColors.primary300, DsColors.gold300],
              ),
              boxShadow: [
                BoxShadow(
                  color: palette.shadow,
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Container(
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: context.dsColors.surface,
              ),
              child: AppAvatar(
                radius: 40,
                imageUrl: user?.imageUrl,
                name: user?.name,
                heroTag: null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
