import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/app_exception.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/shared/services/share_links.dart';
import 'package:ohara/core/shared/services/share_service.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/team_buys/data/team_buys_remote_datasource.dart';
import 'package:ohara/features/team_buys/presentation/team_buys_providers.dart';

/// Shares a team: the in-app address works for anyone with Ohara, and the
/// message names the price so a friend knows why to tap.
Future<void> shareTeam(BuildContext context, Team team) {
  return ShareService.link(
    context: context,
    url: ShareLinks.team(team.code),
    text: context.l10n.teamShareText(
      team.productTitle,
      team.teamPrice?.format() ?? '',
    ),
    imageUrl: team.productImage,
  );
}

/// «اشتري مع صديقاتك» on the product page.
///
/// Hidden when no boutique offers a team price. Otherwise, in order of what
/// she most needs: a price her team already unlocked, the team she is
/// filling, an open team she can join, or the button to start one.
class TeamBuyCard extends ConsumerWidget {
  const TeamBuyCard({super.key, required this.productId});

  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(productTeamsProvider(productId)).value;
    final offer = data?.offers.firstOrNull;
    if (data == null || offer == null) return const SizedBox.shrink();

    final c = context.dsColors;
    final l10n = context.l10n;
    final mine = data.mine.firstOrNull;
    final joinable = data.open.where((team) => !team.isMember).firstOrNull;

    return Padding(
      padding: const EdgeInsets.only(top: DsSpacing.md),
      child: SurfaceCard(
        padding: const EdgeInsets.all(DsSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Icons.groups_rounded, color: c.primary),
                DsGaps.hSm,
                Expanded(
                  child: Text(
                    l10n.teamTitle,
                    style: context.dsText.tileTitle.semibold.tint(c.onSurface),
                  ),
                ),
                DsBadge(
                  label: l10n.teamSaving(offer.savingPercent),
                  tone: DsBadgeTone.sale,
                ),
              ],
            ),
            DsGaps.vXs,
            Text(
              l10n.teamPitch(offer.teamSize, offer.teamPrice.format()),
              style: context.dsText.body.tint(c.onSurface),
            ),
            DsGaps.vSm,
            if (mine != null && mine.unlockedForMe)
              _Note(
                icon: Icons.lock_open_rounded,
                color: c.success,
                text: l10n.teamUnlocked,
              )
            else if (mine != null && mine.status == TeamStatus.open) ...[
              _Seats(team: mine),
              DsGaps.vSm,
              PrimaryButton(
                label: l10n.teamBuyInvite,
                icon: Icons.share_rounded,
                size: DsButtonSize.sm,
                onPressed: () => shareTeam(context, mine),
              ),
            ] else if (joinable != null) ...[
              _Seats(team: joinable),
              DsGaps.vSm,
              PrimaryButton(
                label: l10n.teamJoin,
                icon: Icons.group_add_rounded,
                size: DsButtonSize.sm,
                onPressed: () => _join(context, ref, joinable),
              ),
              DsGaps.vXs,
              GhostButton(
                label: l10n.teamStart,
                size: DsButtonSize.sm,
                onPressed: () => _start(context, ref, offer),
              ),
            ] else
              PrimaryButton(
                label: l10n.teamStart,
                icon: Icons.groups_rounded,
                size: DsButtonSize.sm,
                onPressed: () => _start(context, ref, offer),
              ),
          ],
        ),
      ),
    );
  }

  bool _signedIn(BuildContext context, WidgetRef ref) {
    if (ref.read(authNotifierProvider).isAuthenticated) return true;
    DsSnackbar.error(context, context.l10n.teamSignIn);
    return false;
  }

  Future<void> _start(
    BuildContext context,
    WidgetRef ref,
    TeamOffer offer,
  ) async {
    if (!_signedIn(context, ref)) return;
    try {
      final team = await ref
          .read(teamBuyActionsProvider)
          .start(offer.offerId, productId);
      if (context.mounted) await shareTeam(context, team);
    } catch (error) {
      if (context.mounted) _fail(context, error);
    }
  }

  Future<void> _join(BuildContext context, WidgetRef ref, Team team) async {
    if (!_signedIn(context, ref)) return;
    try {
      await ref.read(teamBuyActionsProvider).join(team.code, productId);
      if (context.mounted) DsSnackbar.success(context, context.l10n.teamJoined);
    } catch (error) {
      if (context.mounted) _fail(context, error);
    }
  }
}

void _fail(BuildContext context, Object error) {
  DsSnackbar.error(
    context,
    error is AppException ? error.message : context.l10n.teamFailed,
  );
}

class _Seats extends StatelessWidget {
  const _Seats({required this.team});

  final Team team;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final left = team.expiresAt.difference(DateTime.now());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (final member in team.members) ...[
              DsAvatar(imageUrl: member.image, name: member.name, size: 32),
              DsGaps.hXxs,
            ],
            for (var seat = 0; seat < team.seatsLeft; seat++) ...[
              CircleAvatar(
                radius: 16,
                backgroundColor: c.surfaceVariant,
                child: Icon(
                  Icons.person_add_alt_1_rounded,
                  size: 16,
                  color: c.onSurfaceVariant,
                ),
              ),
              DsGaps.hXxs,
            ],
          ],
        ),
        DsGaps.vXs,
        Text(
          l10n.teamSeatsLeft(team.seatsLeft, left.inHours.clamp(0, 999)),
          style: context.dsText.caption.tint(c.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: DsSizes.iconSm),
        DsGaps.hXs,
        Expanded(child: Text(text, style: context.dsText.body.tint(color))),
      ],
    );
  }
}

/// A team opened from its link: who is in, and the button to take a seat.
class TeamScreen extends ConsumerWidget {
  const TeamScreen({super.key, required this.code});

  final String code;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final async = ref.watch(teamProvider(code));
    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(title: l10n.teamTitle),
      body: async.when(
        loading: () => const Center(child: DsLoadingIndicator()),
        error: (_, _) => DsErrorState(
          message: l10n.teamNotFound,
          onRetry: () => ref.invalidate(teamProvider(code)),
        ),
        data: (team) => ListView(
          padding: const EdgeInsets.all(DsSpacing.lg),
          children: [
            SurfaceCard(
              onTap: () =>
                  context.push(RoutePaths.productDetailsOf(team.productId)),
              padding: const EdgeInsets.all(DsSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    team.productTitle,
                    style: context.dsText.tileTitle.semibold.tint(c.onSurface),
                  ),
                  DsGaps.vXs,
                  if (team.teamPrice != null)
                    Text(
                      l10n.teamPriceLine(
                        team.teamPrice!.format(),
                        team.price.format(),
                      ),
                      style: context.dsText.body.tint(c.primary),
                    ),
                  DsGaps.vSm,
                  _Seats(team: team),
                ],
              ),
            ),
            DsGaps.vLg,
            if (team.unlockedForMe)
              _Note(
                icon: Icons.lock_open_rounded,
                color: c.success,
                text: l10n.teamUnlocked,
              )
            else if (team.status == TeamStatus.expired)
              _Note(
                icon: Icons.timer_off_outlined,
                color: c.onSurfaceVariant,
                text: l10n.teamExpired,
              )
            else if (team.isMember)
              PrimaryButton(
                label: l10n.teamBuyInvite,
                icon: Icons.share_rounded,
                onPressed: () => shareTeam(context, team),
              )
            else if (team.status == TeamStatus.open)
              PrimaryButton(
                label: l10n.teamJoin,
                icon: Icons.group_add_rounded,
                onPressed: () async {
                  if (!ref.read(authNotifierProvider).isAuthenticated) {
                    DsSnackbar.error(context, l10n.teamSignIn);
                    return;
                  }
                  try {
                    await ref
                        .read(teamBuyActionsProvider)
                        .join(code, team.productId);
                    if (context.mounted) {
                      DsSnackbar.success(context, l10n.teamJoined);
                    }
                  } catch (error) {
                    if (context.mounted) _fail(context, error);
                  }
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// The boutique's side: a team price and size on one of her offers.
Future<void> showTeamTermsSheet(
  BuildContext context, {
  required String offerId,
  required String regularPrice,
}) {
  return DsBottomSheet.showTitled<void>(
    context,
    title: context.l10n.teamTermsTitle,
    subtitle: context.l10n.teamTermsRegular(regularPrice),
    child: _TermsSheet(offerId: offerId),
  );
}

class _TermsSheet extends ConsumerStatefulWidget {
  const _TermsSheet({required this.offerId});

  final String offerId;

  @override
  ConsumerState<_TermsSheet> createState() => _TermsSheetState();
}

class _TermsSheetState extends ConsumerState<_TermsSheet> {
  final _price = TextEditingController();
  int _size = 2;
  bool _busy = false;

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  Future<void> _save({required bool off}) async {
    final l10n = context.l10n;
    final typed = int.tryParse(_price.text.replaceAll(RegExp(r'[^0-9]'), ''));
    if (!off && (typed == null || typed <= 0)) {
      DsSnackbar.error(context, l10n.teamTermsNeedPrice);
      return;
    }
    setState(() => _busy = true);
    try {
      await ref
          .read(teamBuysDataSourceProvider)
          .setTerms(
            widget.offerId,
            teamPrice: off
                ? null
                : Money(raw: '$typed', currency: Currency.syp),
            teamSize: _size,
          );
      if (!mounted) return;
      Navigator.of(context).pop();
      DsSnackbar.success(
        context,
        off ? l10n.teamTermsOff : l10n.teamTermsSaved,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _fail(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        DsInputField(
          controller: _price,
          label: l10n.teamTermsPrice,
          keyboardType: TextInputType.number,
        ),
        DsGaps.vMd,
        Text(l10n.teamTermsSize, style: context.dsText.body.semibold),
        DsGaps.vXs,
        Wrap(
          spacing: DsSpacing.xs,
          children: [
            for (final size in const [2, 3, 4, 5])
              DsChip(
                label: '$size',
                selected: _size == size,
                onTap: () => setState(() => _size = size),
              ),
          ],
        ),
        DsGaps.vLg,
        PrimaryButton(
          label: l10n.teamTermsSave,
          isLoading: _busy,
          onPressed: _busy ? null : () => _save(off: false),
        ),
        DsGaps.vSm,
        GhostButton(
          label: l10n.teamTermsTurnOff,
          onPressed: _busy ? null : () => _save(off: true),
        ),
      ],
    );
  }
}
