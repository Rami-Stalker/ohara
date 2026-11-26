import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/media/authorized_media_image.dart';
import 'package:ohara/core/media/media_variants.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/shared/services/share_links.dart';
import 'package:ohara/core/shared/services/share_service.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/chat/domain/entities/chat_start_request.dart';
import 'package:ohara/features/chat/presentation/widgets/message_seller_button.dart';
import 'package:ohara/features/salons/domain/entities/salon.dart';
import 'package:ohara/features/salons/presentation/providers/salons_providers.dart';
import 'package:ohara/features/salons/presentation/widgets/salon_labels.dart';
import 'package:ohara/features/salons/presentation/widgets/salon_service_tile.dart';
import 'package:url_launcher/url_launcher.dart';

/// One salon's page.
///
/// Deliberately shaped like a boutique's page, because it answers the same
/// question in the same order: who are you, where are you, what do you do and
/// what does it cost, what do people say — and one obvious way to act.
class SalonScreen extends ConsumerWidget {
  const SalonScreen({super.key, required this.salonId});

  /// An id or a slug. A shared link carries the slug.
  final String salonId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final async = ref.watch(salonProvider(salonId));

    return Scaffold(
      backgroundColor: c.background,
      body: async.when(
        loading: () => const Center(child: DsLoadingIndicator()),
        error: (_, _) => DsErrorState(
          title: context.l10n.salonNotFound,
          message: context.l10n.salonNotFoundBody,
          onRetry: () => ref.invalidate(salonProvider(salonId)),
        ),
        data: (salon) => _Body(salon: salon),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.salon});

  final Salon salon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final reviews = ref.watch(salonReviewsProvider(salon.id));
    // Her own salon, opened through «معاينة كزبونة». She sees exactly what a
    // customer sees, minus the buttons the server would refuse her: a salon
    // cannot book itself or message itself.
    final me = ref.watch(authNotifierProvider.select((s) => s.user?.id));
    final isMine = me != null && salon.owner?.id == me;
    // Normally already filtered by the server; checked again so a stale page
    // never offers a booking the server will refuse.
    final menu = salon.services
        .where((service) => service.bookableAt(salonTravels: salon.homeService))
        .toList(growable: false);
    final categories = [
      for (final category in salon.categories)
        if (menu.any((service) => service.category == category)) category,
    ];

    return CustomScrollView(
      slivers: [
        _Header(salon: salon),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            DsSpacing.lg,
            DsSpacing.md,
            DsSpacing.lg,
            DsSpacing.xxxl,
          ),
          sliver: SliverList.list(
            children: [
              _Identity(salon: salon),
              DsGaps.vMd,
              _Actions(salon: salon, isMine: isMine),
              DsGaps.vLg,

              if (salon.about != null && salon.about!.trim().isNotEmpty) ...[
                Text(
                  salon.about!,
                  style: context.dsText.body
                      .tint(c.onSurfaceVariant)
                      .copyWith(height: 1.7),
                ),
                DsGaps.vLg,
              ],

              _SectionTitle(context.l10n.salonServices),
              if (menu.isEmpty)
                DsEmptyState(
                  icon: Icons.spa_outlined,
                  title: context.l10n.salonNoServicesYet,
                  message: context.l10n.salonMessageToAsk,
                )
              else
                // Grouped by category, because a menu of thirty services with
                // no headings is a menu nobody reads to the bottom of.
                ...categories.expand(
                  (category) => [
                    DsGaps.vSm,
                    Text(
                      SalonLabels.category(context.l10n, category),
                      style: context.dsText.labelLarge.semibold.tint(c.primary),
                    ),
                    DsGaps.vXs,
                    ...menu
                        .where((service) => service.category == category)
                        .map(
                          (service) => Padding(
                            padding: const EdgeInsets.only(
                              bottom: DsSpacing.sm,
                            ),
                            child: SalonServiceTile(
                              service: service,
                              onBook: isMine
                                  ? null
                                  : () => context.push(
                                      RoutePaths.salonBookingOf(
                                        salon.id,
                                        service.id,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                  ],
                ),

              DsGaps.vLg,
              _SectionTitle(context.l10n.salonOpeningHours),
              _Hours(salon: salon),

              DsGaps.vLg,
              _SectionTitle(context.l10n.salonEditorSectionLocation),
              _Location(salon: salon),

              DsGaps.vLg,
              _SectionTitle(
                salon.hasBeenReviewed
                    ? context.l10n.salonReviewsCount(salon.reviewsCount)
                    : context.l10n.salonReviews,
              ),
              if (reviews.isLoading && reviews.items.isEmpty)
                const DsLoadingIndicator()
              else if (reviews.items.isEmpty)
                Text(
                  // A failed load says the same as an empty one here: the
                  // page is about the salon, and the count above is true.
                  context.l10n.salonNoReviews,
                  style: context.dsText.cardSubtitle.tint(c.onSurfaceVariant),
                )
              else ...[
                for (final review in reviews.items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: DsSpacing.sm),
                    child: _ReviewCard(
                      review: review,
                      // Her answer, under the review, where the next customer
                      // reads both.
                      onReply: isMine
                          ? () =>
                                unawaited(_replyToReview(context, ref, review))
                          : null,
                    ),
                  ),
                // Every review, not only the first twenty.
                if (reviews.hasMore)
                  DsButton(
                    label: context.l10n.showMore,
                    variant: DsButtonVariant.ghost,
                    isLoading: reviews.isLoadingMore,
                    onPressed: ref
                        .read(salonReviewsProvider(salon.id).notifier)
                        .loadMore,
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: DsSpacing.xs),
    child: Text(
      title,
      style: context.dsText.sectionTitle.tint(context.dsColors.onSurface),
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.salon});

  final Salon salon;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final url = salon.coverUrl ?? salon.logoUrl;

    return SliverAppBar(
      expandedHeight: 240,
      pinned: true,
      backgroundColor: c.surface,
      leading: const _GlassBack(),
      flexibleSpace: FlexibleSpaceBar(
        background: Stack(
          fit: StackFit.expand,
          children: [
            if (url != null && url.isNotEmpty)
              AuthorizedMediaImage(url: url)
            else
              DecoratedBox(
                decoration: BoxDecoration(gradient: context.primaryGradient),
              ),
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(gradient: context.imageScrim),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlassBack extends StatelessWidget {
  const _GlassBack();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(DsSpacing.xs),
    child: DsIconButton(
      icon: Icons.arrow_back_rounded,
      tooltip: context.l10n.a11yBack,
      variant: DsIconButtonVariant.glass,
      onPressed: () =>
          context.canPop() ? context.pop() : context.go(RoutePaths.salons),
    ),
  );
}

class _Identity extends StatelessWidget {
  const _Identity({required this.salon});

  final Salon salon;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            // The logo beside the name, when the cover above is a different
            // photograph — otherwise it would be the same picture twice.
            if (salon.logoUrl != null &&
                salon.logoUrl!.isNotEmpty &&
                salon.coverUrl != null &&
                salon.coverUrl!.isNotEmpty) ...[
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: c.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: AuthorizedMediaImage(
                  url: salon.logoUrl!,
                  variantWidth: MediaVariants.thumbnail,
                  fallback: ColoredBox(color: c.surfaceVariant),
                ),
              ),
              const SizedBox(width: DsSpacing.sm),
            ],
            Expanded(
              child: Text(
                salon.name,
                style: context.dsText.screenTitle.tint(c.onSurface),
              ),
            ),
            if (salon.hasBeenReviewed) ...[
              Icon(Icons.star_rounded, size: 18, color: c.warning),
              DsGaps.hXxxs,
              Text(
                salon.rating.toStringAsFixed(1),
                style: context.dsText.body.semibold.tint(c.onSurface),
              ),
            ],
          ],
        ),
        if (salon.tagline != null && salon.tagline!.isNotEmpty) ...[
          DsGaps.vXxs,
          Text(
            salon.tagline!,
            style: context.dsText.cardSubtitle.tint(c.onSurfaceVariant),
          ),
        ],
        DsGaps.vXs,
        Wrap(
          spacing: DsSpacing.xs,
          runSpacing: DsSpacing.xxs,
          children: [
            // Facts, not controls. A `DsChip` with no handler is the design
            // system's "unavailable" treatment — dimmed and struck through —
            // which made «خدمة منزلية» read as *no* home service.
            _Fact(label: salon.area, icon: Icons.place_outlined),
            if (salon.homeService)
              _Fact(
                label: context.l10n.salonHomeService,
                icon: Icons.home_outlined,
                highlighted: true,
              ),
            if (salon.servicesCount > 0)
              _Fact(
                label: context.l10n.salonServicesCount(salon.servicesCount),
                icon: Icons.spa_outlined,
              ),
          ],
        ),
      ],
    );
  }
}

/// One fact about the salon, as a quiet pill. Not tappable, and not drawn as
/// though it were.
class _Fact extends StatelessWidget {
  const _Fact({
    required this.label,
    required this.icon,
    this.highlighted = false,
  });

  final String label;
  final IconData icon;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final fg = highlighted ? c.primary : c.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: DsSpacing.sm,
        vertical: DsSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: highlighted
            ? c.primary.withValues(alpha: 0.10)
            : c.surfaceVariant,
        borderRadius: DsRadius.borderFull,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: fg),
          DsGaps.hXxs,
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.dsText.caption.semibold.tint(fg),
            ),
          ),
        ],
      ),
    );
  }
}

/// What she can do from here, in the order she is likely to want it.
class _Actions extends StatelessWidget {
  const _Actions({required this.salon, required this.isMine});

  final Salon salon;
  final bool isMine;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        // A salon has no inbox of its own: a question about an appointment
        // goes to the woman who runs it, through `MessageSellerButton` and the
        // chat that already exists. No second messaging system.
        if (salon.owner != null && !isMine)
          Expanded(
            child: MessageSellerButton(
              label: context.l10n.salonMessageSalon,
              variant: DsButtonVariant.tonal,
              request: ChatStartRequest.peer(peerId: salon.owner!.id),
            ),
          ),
        if (salon.owner == null || isMine) const Spacer(),
        if (salon.phone != null && salon.phone!.isNotEmpty) ...[
          const SizedBox(width: DsSpacing.sm),
          DsIconButton(
            icon: Icons.call_outlined,
            tooltip: context.l10n.salonCall,
            variant: DsIconButtonVariant.surface,
            onPressed: () => _launch(
              context,
              Uri(scheme: 'tel', path: salon.phone!.replaceAll(' ', '')),
            ),
          ),
        ],
        // WhatsApp is how most salons here actually take questions; the
        // number was collected by the editor and, until now, never shown.
        if (salon.whatsapp != null && salon.whatsapp!.trim().isNotEmpty) ...[
          const SizedBox(width: DsSpacing.sm),
          DsIconButton(
            icon: Icons.chat_outlined,
            tooltip: context.l10n.salonWhatsapp,
            variant: DsIconButtonVariant.surface,
            onPressed: () => _launch(context, _whatsappUri(salon.whatsapp!)),
          ),
        ],
        const SizedBox(width: DsSpacing.sm),
        DsIconButton(
          icon: Icons.ios_share_rounded,
          tooltip: context.l10n.salonShare,
          variant: DsIconButtonVariant.surface,
          // Through the same registry every other share uses, so a salon link
          // previews in WhatsApp and opens the app exactly as a product link
          // does. The slug travels, not the id.
          onPressed: () => unawaited(
            ShareService.link(
              context: context,
              url: ShareLinks.salon(salon.slug),
              text: '${salon.name} — ${salon.area}',
              imageUrl: salon.coverUrl ?? salon.logoUrl,
            ),
          ),
        ),
      ],
    );
  }
}

/// «عرض الموقع والخريطة للصالون».
///
/// Opened in whichever maps app she has, rather than drawn here. There is no
/// map SDK in this project and adding one would drag in an API key, a billing
/// account and a native dependency for a single screen — while `url_launcher`
/// is already used for exactly this by the courier's round.
class _Location extends StatelessWidget {
  const _Location({required this.salon});

  final Salon salon;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    return SurfaceCard(
      padding: const EdgeInsets.all(DsSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.place_rounded, size: 18, color: c.primary),
              const SizedBox(width: DsSpacing.xs),
              Expanded(
                child: Text(
                  salon.fullAddress,
                  style: context.dsText.body.tint(c.onSurface),
                ),
              ),
            ],
          ),
          DsGaps.vSm,
          DsButton(
            label: context.l10n.salonOpenMap,
            icon: Icons.map_outlined,
            variant: DsButtonVariant.tonal,
            size: DsButtonSize.md,
            onPressed: () => _launch(context, Uri.parse(_mapsUrl)),
          ),
        ],
      ),
    );
  }

  /// A dropped pin when there is one, otherwise a search for the written
  /// address — which still lands her in the right street.
  String get _mapsUrl => salon.hasCoordinates
      ? 'https://www.google.com/maps/search/?api=1&query='
            '${salon.latitude},${salon.longitude}'
      : 'https://www.google.com/maps/search/?api=1&query='
            '${Uri.encodeComponent(salon.fullAddress)}';
}

class _Hours extends StatelessWidget {
  const _Hours({required this.salon});

  final Salon salon;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    if (salon.hours.isEmpty) {
      return Text(
        context.l10n.salonNoHoursYet,
        style: context.dsText.cardSubtitle.tint(c.onSurfaceVariant),
      );
    }

    // Today on the salon's calendar, not the phone's.
    final today =
        SalonLabels.salonClock(DateTime.now(), salon.utcOffsetMinutes).weekday %
        7;
    // The week as it is lived here: Saturday first, Friday last.
    final week = [...salon.hours]
      ..sort((a, b) => ((a.weekday + 1) % 7).compareTo((b.weekday + 1) % 7));
    return SurfaceCard(
      padding: const EdgeInsets.symmetric(
        horizontal: DsSpacing.md,
        vertical: DsSpacing.xs,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final day in week)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: DsSpacing.xxs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    SalonLabels.weekday(context.l10n, day.weekday),
                    style: day.weekday == today
                        ? context.dsText.body.semibold.tint(c.primary)
                        : context.dsText.body.tint(c.onSurface),
                  ),
                  const SizedBox(width: DsSpacing.md),
                  // A day with a break is two spans, one per line: on a small
                  // phone the two side by side ran off the card.
                  Expanded(
                    child: Align(
                      // The far edge, where «مسكّر» sits too; the clock
                      // itself reads left to right.
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text(
                        day.isClosed
                            ? context.l10n.salonClosed
                            : day.hasBreak
                            ? '${day.opensAt} – ${day.breakStartsAt}\n'
                                  '${day.breakEndsAt} – ${day.closesAt}'
                            : '${day.opensAt} – ${day.closesAt}',
                        textAlign: TextAlign.end,
                        textDirection: day.isClosed ? null : TextDirection.ltr,
                        style: context.dsText.cardSubtitle.tint(
                          day.isClosed ? c.onSurfaceVariant : c.onSurface,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({required this.review, this.onReply});

  final SalonReview review;

  /// Offered only to the salon's owner.
  final VoidCallback? onReply;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    return SurfaceCard(
      padding: const EdgeInsets.all(DsSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  review.user?.name ?? context.l10n.salonCustomerFallback,
                  style: context.dsText.tileTitle.semibold.tint(c.onSurface),
                ),
              ),
              for (var star = 1; star <= 5; star += 1)
                Icon(
                  star <= review.rating
                      ? Icons.star_rounded
                      : Icons.star_border_rounded,
                  size: 15,
                  color: c.warning,
                ),
            ],
          ),
          // Every rating here is verified by construction — only a completed
          // appointment can produce one — so it is stated rather than implied.
          DsGaps.vXxxs,
          Text(
            context.l10n.salonVerifiedVisit,
            style: context.dsText.micro.tint(c.successInk),
          ),
          if (review.body != null && review.body!.isNotEmpty) ...[
            DsGaps.vXs,
            Text(
              review.body!,
              style: context.dsText.body.tint(c.onSurfaceVariant),
            ),
          ],
          if (review.salonReply != null && review.salonReply!.isNotEmpty) ...[
            DsGaps.vSm,
            Container(
              padding: const EdgeInsets.all(DsSpacing.sm),
              decoration: BoxDecoration(
                color: c.surfaceVariant,
                borderRadius: DsRadius.borderMd,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    context.l10n.salonReply,
                    style: context.dsText.micro.semibold.tint(c.primary),
                  ),
                  DsGaps.vXxxs,
                  Text(
                    review.salonReply!,
                    style: context.dsText.cardSubtitle.tint(c.onSurface),
                  ),
                ],
              ),
            ),
          ],
          if (onReply != null) ...[
            DsGaps.vXs,
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: DsButton(
                label: review.salonReply == null || review.salonReply!.isEmpty
                    ? context.l10n.salonReplyToReview
                    : context.l10n.salonEditReply,
                icon: Icons.reply_rounded,
                size: DsButtonSize.sm,
                isExpanded: false,
                variant: DsButtonVariant.ghost,
                onPressed: onReply,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Hands a link to whichever app answers it — the dialler, WhatsApp, maps.
///
/// No `canLaunchUrl` pre-check: on Android 11+ it answers false for any scheme
/// the manifest has not declared, which made the call and map buttons do
/// nothing at all. Launching and reporting a failure is both simpler and true.
Future<void> _launch(BuildContext context, Uri uri) async {
  var opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    opened = false;
  }
  if (!opened && context.mounted) {
    DsSnackbar.show(
      context,
      message: context.l10n.salonLinkOpenFailed,
      type: DsSnackbarType.warning,
    );
  }
}

/// `wa.me` wants an international number with no plus and no spaces. Salons
/// type their WhatsApp the way they say it — «0944 123 456» — so a local
/// Syrian number is given its country code here.
Uri _whatsappUri(String raw) {
  var digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.startsWith('00')) digits = digits.substring(2);
  if (digits.startsWith('0')) digits = '963${digits.substring(1)}';
  if (digits.length == 9 && digits.startsWith('9')) digits = '963$digits';
  return Uri.parse('https://wa.me/$digits');
}

/// The owner answers a review. One reply per review; writing again replaces it.
Future<void> _replyToReview(
  BuildContext context,
  WidgetRef ref,
  SalonReview review,
) async {
  final body = await DsBottomSheet.show<String>(
    context,
    builder: (_) => _ReplySheet(initial: review.salonReply ?? ''),
  );
  if (body == null || body.trim().isEmpty || !context.mounted) return;
  try {
    await ref
        .read(salonOwnerActionsProvider)
        .replyToReview(review.id, body.trim());
    if (!context.mounted) return;
    DsSnackbar.success(context, context.l10n.salonReplySent);
  } catch (_) {
    if (!context.mounted) return;
    DsSnackbar.error(context, context.l10n.salonActionFailed);
  }
}

class _ReplySheet extends StatefulWidget {
  const _ReplySheet({required this.initial});

  final String initial;

  @override
  State<_ReplySheet> createState() => _ReplySheetState();
}

class _ReplySheetState extends State<_ReplySheet> {
  late final _body = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DsSheetScaffold(
      title: context.l10n.salonReplyToReview,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          DsInputField(
            controller: _body,
            hint: context.l10n.salonReplyHint,
            maxLines: 4,
            minLines: 2,
            maxLength: 1000,
          ),
          DsGaps.vMd,
          DsButton(
            label: context.l10n.salonSend,
            onPressed: () => Navigator.of(context).pop(_body.text),
          ),
          DsGaps.vSm,
        ],
      ),
    );
  }
}
