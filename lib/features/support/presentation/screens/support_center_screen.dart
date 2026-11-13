import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/utils/relative_time.dart';
import 'package:ohara/features/settings/presentation/widgets/help_sheet.dart';
import 'package:ohara/features/support/domain/entities/support_ticket.dart';
import 'package:ohara/features/support/presentation/providers/support_providers.dart';
import 'package:ohara/features/support/presentation/widgets/support_labels.dart';

/// «الدعم الفني» — the way to a person.
///
/// The FAQ answers what most women arrive with; this is for everything it does
/// not. The server and the admin desk have handled tickets for a while, but
/// the customer had no door into them: the profile's «مركز الدعم» row only
/// appeared when an email or phone number was configured, and even then it
/// left the app. Here the conversation stays in the app, keeps its history,
/// and the answer arrives as a notification.
class SupportCenterScreen extends ConsumerWidget {
  const SupportCenterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tickets = ref.watch(supportTicketsProvider);

    return OharaScrollPage(
      onRefresh: () => ref.refresh(supportTicketsProvider.future),
      slivers: [
        PremiumAppBar(title: l10n.supportTitle, showBack: true),
        const SliverPadding(
          padding: EdgeInsets.fromLTRB(
            DsSpacing.lg,
            DsSpacing.md,
            DsSpacing.lg,
            DsSpacing.lg,
          ),
          sliver: SliverToBoxAdapter(child: _IntroCard()),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: DsSpacing.lg),
          sliver: SliverToBoxAdapter(
            child: Text(
              l10n.supportMyConversations,
              style: context.dsText.tileTitle.bold.tint(
                context.dsColors.onSurface,
              ),
            ),
          ),
        ),
        ...tickets.when(
          loading: () => const [
            SliverPadding(
              padding: EdgeInsets.all(DsSpacing.xxl),
              sliver: SliverToBoxAdapter(child: DsLoadingIndicator()),
            ),
          ],
          error: (_, _) => [
            SliverToBoxAdapter(
              child: DsErrorState(
                message: l10n.supportLoadError,
                onRetry: () => ref.invalidate(supportTicketsProvider),
              ),
            ),
          ],
          data: (list) => list.isEmpty
              ? [
                  SliverToBoxAdapter(
                    child: DsEmptyState(
                      icon: Icons.support_agent_rounded,
                      title: l10n.supportEmptyTitle,
                      message: l10n.supportEmptyBody,
                    ),
                  ),
                ]
              : [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      DsSpacing.lg,
                      DsSpacing.sm,
                      DsSpacing.lg,
                      DsSpacing.xxl,
                    ),
                    sliver: SliverList.separated(
                      itemCount: list.length,
                      separatorBuilder: (_, _) => DsGaps.vSm,
                      itemBuilder: (context, index) =>
                          SupportTicketTile(ticket: list[index]),
                    ),
                  ),
                ],
        ),
      ],
    );
  }
}

class _IntroCard extends StatelessWidget {
  const _IntroCard();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.dsColors;

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.support_agent_rounded,
                size: DsSizes.iconLg,
                color: colors.primary,
              ),
              DsGaps.hSm,
              Expanded(
                child: Text(
                  l10n.supportIntroTitle,
                  style: context.dsText.cardTitle.bold.tint(colors.onSurface),
                ),
              ),
            ],
          ),
          DsGaps.vXs,
          Text(
            l10n.supportIntroBody,
            style: context.dsText.body.tint(colors.onSurfaceVariant),
          ),
          DsGaps.vMd,
          PrimaryButton(
            label: l10n.supportNewConversation,
            icon: Icons.edit_outlined,
            onPressed: () => context.push(RoutePaths.supportNew),
          ),
          DsGaps.vXs,
          DsButton(
            label: l10n.helpAndFaq,
            icon: Icons.help_outline_rounded,
            variant: DsButtonVariant.tonal,
            onPressed: () => showHelpSheet(context, offerSupport: false),
          ),
        ],
      ),
    );
  }
}

/// One conversation in the list.
class SupportTicketTile extends StatelessWidget {
  const SupportTicketTile({super.key, required this.ticket});

  final SupportTicket ticket;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.dsColors;

    return SurfaceCard(
      onTap: () => context.push(RoutePaths.supportTicketOf(ticket.id)),
      child: Row(
        children: [
          Icon(
            supportCategoryIcon(ticket.category),
            size: DsSizes.iconMd,
            color: colors.primary,
          ),
          DsGaps.hMd,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ticket.subject,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.dsText.body.semibold.tint(colors.onSurface),
                ),
                DsGaps.vXxs,
                Text(
                  '${l10n.supportCategoryLabel(ticket.category)} · '
                  '${l10n.supportMessagesCount(ticket.messagesCount)} · '
                  '${formatRelativeTime(l10n, ticket.lastActivity)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.dsText.caption,
                ),
              ],
            ),
          ),
          DsGaps.hSm,
          DsBadge(
            label: l10n.supportStatusLabel(ticket.status),
            tone: supportStatusTone(ticket.status),
          ),
        ],
      ),
    );
  }
}
