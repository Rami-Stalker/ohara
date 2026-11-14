import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/media/authorized_media_image.dart';
import 'package:ohara/core/media/media_variants.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/core/utils/arabic_numerals.dart';
import 'package:ohara/features/cart/presentation/providers/cart_providers.dart';
import 'package:ohara/features/chat/domain/entities/chat_message_entity.dart';
import 'package:ohara/features/chat/domain/entities/chat_start_request.dart';
import 'package:ohara/features/chat/presentation/widgets/message_seller_button.dart';
import 'package:ohara/features/checkout/domain/entities/checkout.dart';
import 'package:ohara/features/checkout/domain/entities/order.dart';
import 'package:ohara/features/checkout/presentation/order_labels.dart';
import 'package:ohara/features/checkout/presentation/providers/checkout_providers.dart';
import 'package:ohara/features/checkout/presentation/providers/order_detail_notifier.dart';
import 'package:ohara/features/checkout/presentation/widgets/cod_confirmation_sheet.dart';
import 'package:ohara/features/checkout/presentation/widgets/gift_details_card.dart';
import 'package:ohara/features/checkout/presentation/widgets/order_status_chip.dart';
import 'package:ohara/features/checkout/presentation/widgets/payment_action_card.dart';
import 'package:ohara/features/policies/presentation/widgets/policy_link.dart';
import 'package:ohara/features/reputation/presentation/providers/reputation_provider.dart';
import 'package:ohara/features/reputation/presentation/widgets/review_composer.dart';
import 'package:ohara/l10n/app_localizations.dart';

/// One order, and what is happening to it.
///
/// **Why it polls.** Tracking is the screen a shopper opens *because* she is
/// waiting: the seller marks a parcel ready, a courier picks it up, the status
/// moves — and the page was a snapshot taken when she opened it, with no pull
/// to refresh either. So it re-reads itself every half minute while the order
/// is still in flight, stops the moment it is delivered or cancelled, and
/// stops whenever the app is in the background so a phone in a pocket is not
/// polling the API all afternoon. Pull-to-refresh is there for the impatient.
class OrderDetailScreen extends ConsumerStatefulWidget {
  const OrderDetailScreen({super.key, required this.orderId});

  final String orderId;

  @override
  ConsumerState<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends ConsumerState<OrderDetailScreen>
    with WidgetsBindingObserver {
  /// Often enough that a shipment notice arrives while she is looking at the
  /// page; rarely enough to be invisible on a metered connection.
  static const Duration _pollEvery = Duration(seconds: 30);

  Timer? _poll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Back from the background: whatever happened while she was away is
      // exactly what she opened the app to see.
      unawaited(
        ref.read(orderDetailNotifierProvider(widget.orderId).notifier).load(),
      );
    } else {
      _poll?.cancel();
      _poll = null;
    }
  }

  void _syncPolling({required bool inFlight}) {
    if (!inFlight) {
      _poll?.cancel();
      _poll = null;
      return;
    }
    _poll ??= Timer.periodic(_pollEvery, (_) {
      if (!mounted) return;
      unawaited(
        ref.read(orderDetailNotifierProvider(widget.orderId).notifier).load(),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final orderId = widget.orderId;
    final state = ref.watch(orderDetailNotifierProvider(orderId));
    final notifier = ref.read(orderDetailNotifierProvider(orderId).notifier);
    final order = state.order;

    // Arm or disarm after the frame — the timer is a side effect of what the
    // order now says, and build must stay free of them.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _syncPolling(inFlight: order?.status.isInFlight ?? false);
      }
    });

    ref.listen(orderDetailNotifierProvider(orderId).select((s) => s.error), (
      _,
      error,
    ) {
      if (error != null) {
        DsSnackbar.show(context, message: error, type: DsSnackbarType.error);
      }
    });

    return OharaScrollPage(
      onRefresh: notifier.load,
      slivers: [
        PremiumAppBar(
          title: order?.number ?? context.l10n.orderTitle,
          showBack: true,
        ),
        if (state.isLoading && order == null)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: DsLoadingIndicator(),
          )
        else if (order == null && state.error != null)
          // A dropped connection is not a missing order: say what went wrong
          // and let her try again rather than telling her it does not exist.
          SliverFillRemaining(
            hasScrollBody: false,
            child: DsErrorState(message: state.error, onRetry: notifier.load),
          )
        else if (order == null)
          SliverFillRemaining(
            hasScrollBody: false,
            child: DsEmptyState(
              icon: Icons.receipt_long_rounded,
              title: context.l10n.orderNotFound,
            ),
          )
        else
          SliverToBoxAdapter(
            child: _Body(order: order, state: state, notifier: notifier),
          ),
      ],
    );
  }
}

/// Tells her the order is waiting, and gives her the one field that ends it.
class _CodConfirmationBanner extends StatelessWidget {
  const _CodConfirmationBanner({required this.orderId, required this.notifier});

  final String orderId;
  final OrderDetailNotifier notifier;

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;
    final l10n = context.l10n;

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.sms_outlined, size: 18, color: colors.warning),
              const SizedBox(width: DsSpacing.sm),
              Expanded(
                child: Text(
                  l10n.codAwaitingBanner,
                  style: context.dsText.body.tint(colors.onSurface),
                ),
              ),
            ],
          ),
          const SizedBox(height: DsSpacing.sm),
          PrimaryButton(
            label: l10n.codEnterCode,
            onPressed: () async {
              // The order is already held and its challenge already sent, so
              // there is nothing to re-request here — the sheet opens on a
              // resend if the first message never arrived.
              final confirmed = await showCodConfirmationSheet(
                context,
                orderId: orderId,
                assurance: const CodAssurance(required: 'order_confirmation'),
              );
              if (confirmed) await notifier.load();
            },
          ),
        ],
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({
    required this.order,
    required this.state,
    required this.notifier,
  });

  final OrderDetail order;
  final OrderDetailState state;
  final OrderDetailNotifier notifier;

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;
    final payment = order.payment;
    // Whether she still has something to do is the server's answer now — the
    // rail says so. `method != 'cod'` put a confirm button on a wallet payment
    // that had already settled and on a courier-collect one that settles at
    // the door.
    final needsPaymentStep = payment != null && payment.needsCustomerAction;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        DsSpacing.lg,
        DsSpacing.md,
        DsSpacing.lg,
        DsSpacing.xxl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              OrderStatusChip(status: order.status),
              const SizedBox(width: DsSpacing.sm),
              if (order.isSplit)
                Text(
                  context.l10n.checkoutSplitShipments(order.sellersCount),
                  style: context.dsText.bodySmall.tint(colors.onSurfaceVariant),
                ),
            ],
          ),
          const SizedBox(height: DsSpacing.lg),

          if (order.deliveryWindow case final window?) ...[
            _DeliveryWindowCard(window: window, orderNumber: order.number),
            const SizedBox(height: DsSpacing.lg),
          ],

          // The way back into a held order.
          //
          // Without this the confirmation sheet at checkout would be the only
          // door: dismiss it once — or lose signal on the way — and a placed
          // order sits waiting for a code with nothing on screen saying so, and
          // nowhere to type one.
          if (order.awaitingCodConfirmation) ...[
            _CodConfirmationBanner(orderId: order.id, notifier: notifier),
            const SizedBox(height: DsSpacing.lg),
          ],

          // One card per seller. A basket spanning several sellers becomes
          // several parcels, each tracked, cancelled and returned on its own
          // timeline — so the screen shows them as separate things rather than
          // flattening them into one list of items (Q40/Q89).
          _section(context, context.l10n.checkoutShipments),
          for (final parcel in order.sellerOrders) ...[
            _ParcelCard(parcel: parcel, orderId: order.id),
            const SizedBox(height: DsSpacing.sm),
          ],
          const SizedBox(height: DsSpacing.lg),

          if (order.gift case final gift?) ...[
            GiftDetailsCard(
              gift: gift,
              recipientName: order.shipping.recipientName,
            ),
            const SizedBox(height: DsSpacing.lg),
          ],
          _section(
            context,
            order.gift != null
                ? context.l10n.giftRecipientAddress
                : context.l10n.checkoutDeliveryAddress,
          ),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _kv(
                  context,
                  order.shipping.recipientName,
                  order.shipping.recipientPhone,
                ),
                DsGaps.vXxs,
                Text(
                  // The Arabic list comma, and the governorate only when it
                  // is not the city again («دمشق، دمشق»).
                  [
                    order.shipping.addressLine,
                    order.shipping.city,
                    if (order.shipping.governorate != order.shipping.city)
                      order.shipping.governorate,
                  ].where((part) => part.trim().isNotEmpty).join('، '),
                  style: context.dsText.body.tint(colors.onSurfaceVariant),
                ),
                if (order.shipping.landmark != null)
                  Text(
                    context.l10n.checkoutLandmarkValue(
                      order.shipping.landmark!,
                    ),
                    style: context.dsText.body.tint(colors.onSurfaceVariant),
                  ),
                if (order.privacyMaskEnabled) ...[
                  DsGaps.vXxs,
                  Row(
                    children: [
                      Icon(
                        Icons.visibility_off_outlined,
                        size: DsSizes.iconXs,
                        color: colors.primary,
                      ),
                      DsGaps.hXxs,
                      Expanded(
                        child: Text(
                          context.l10n.orderPrivacyMaskOn,
                          style: context.dsText.caption.tint(colors.primary),
                        ),
                      ),
                    ],
                  ),
                ],
                if (order.deliveryInstructions != null)
                  Padding(
                    padding: const EdgeInsets.only(top: DsSpacing.xxs),
                    child: Text(
                      context.l10n.checkoutNote(order.deliveryInstructions!),
                      style: context.dsText.body.tint(colors.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: DsSpacing.lg),

          if (payment != null) ...[
            _section(context, context.l10n.checkoutPayment),
            SurfaceCard(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.l10n.paymentMethodName(payment.method),
                      style: context.dsText.body.semibold.tint(
                        colors.onSurface,
                      ),
                    ),
                  ),
                  OrderStatusChip.raw(payment.status),
                ],
              ),
            ),
            if (needsPaymentStep) ...[
              const SizedBox(height: DsSpacing.sm),
              PaymentActionCard(payment: payment, onSettled: notifier.load),
            ],
            const SizedBox(height: DsSpacing.lg),
          ],

          _section(context, context.l10n.checkoutSummary),
          SurfaceCard(
            child: Column(
              children: [
                _money(
                  context,
                  context.l10n.checkoutSubtotal,
                  order.itemsSubtotal,
                ),
                if (!order.discountTotal.isZero)
                  _money(
                    context,
                    context.l10n.checkoutDiscount,
                    order.discountTotal,
                  ),
                _money(
                  context,
                  context.l10n.checkoutDelivery,
                  order.shippingTotal,
                ),
                if (!order.walletApplied.isZero)
                  _money(
                    context,
                    context.l10n.checkoutFromWallet,
                    order.walletApplied,
                  ),
                const Divider(height: DsSpacing.lg),
                _money(
                  context,
                  context.l10n.checkoutTotal,
                  order.grandTotal,
                  emphasize: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: DsSpacing.lg),

          // Q51 — «الاثنين». Tapping through is what issues her invoice; see
          // OrderInvoicesScreen for why that is not done on order placement.
          _InvoicesAction(orderId: order.id),
          const SizedBox(height: DsSpacing.lg),

          _section(context, context.l10n.checkoutTracking),
          _Timeline(
            events: order.timeline,
            // Only worth naming when there is more than one boutique to
            // tell apart.
            sellerNames: order.isSplit
                ? {for (final p in order.sellerOrders) p.id: p.sellerName}
                : const {},
          ),

          // «اطلبيه مرة تانية» — once the order has run its course. The
          // server adds what is still on sale and says what it could not.
          if (_canReorder(order)) ...[
            const SizedBox(height: DsSpacing.xl),
            _ReorderAction(notifier: notifier, isActing: state.isActing),
          ],

          if (order.isCancellable) ...[
            const SizedBox(height: DsSpacing.xl),
            SecondaryButton(
              label: context.l10n.checkoutCancelOrder,
              isLoading: state.isActing,
              onPressed: state.isActing
                  ? null
                  : () => _confirmCancel(context, notifier),
            ),
          ],

          // Where a complaint actually starts, and the two documents that
          // govern it. On the order rather than in a help menu because a
          // dispute is always *about* a specific parcel, and the process
          // begins with the seller — which the copy says before the links do.
          const SizedBox(height: DsSpacing.xl),
          PolicyNotice(
            message: context.l10n.orderPolicyNotice,
            links: [
              PolicyLink(
                label: context.l10n.policiesLinkDisputes,
                slug: PolicySlugs.disputes,
              ),
              PolicyLink(
                label: context.l10n.policiesLinkReturns,
                slug: PolicySlugs.returns,
              ),
            ],
          ),

          // When the boutique is not the answer — a payment that went wrong,
          // a parcel nobody will own — the platform is. Opened about this
          // order, so she never retypes its number.
          const SizedBox(height: DsSpacing.lg),
          Text(
            context.l10n.supportAboutOrder,
            textAlign: TextAlign.center,
            style: context.dsText.bodySmall.tint(colors.onSurfaceVariant),
          ),
          DsGaps.vXs,
          DsButton(
            label: context.l10n.supportContactAction,
            icon: Icons.support_agent_rounded,
            variant: DsButtonVariant.tonal,
            size: DsButtonSize.sm,
            onPressed: () =>
                context.push(RoutePaths.supportNewAboutOrder(order.number)),
          ),
        ],
      ),
    );
  }

  static bool _canReorder(OrderDetail order) =>
      order.sellerOrders.any((parcel) => parcel.items.isNotEmpty) &&
      const {
        OrderStatus.delivered,
        OrderStatus.partiallyDelivered,
        OrderStatus.partiallyCancelled,
        OrderStatus.cancelled,
        OrderStatus.closed,
      }.contains(order.status);

  Future<void> _confirmCancel(
    BuildContext context,
    OrderDetailNotifier notifier,
  ) async {
    final l10n = context.l10n;
    // Why, first — optional, one tap, and the boutique reads it on the
    // parcel. Backing out of the sheet backs out of the cancellation.
    const skip = '';
    final reason = await DsBottomSheet.choose<String>(
      context,
      title: l10n.cancelReasonTitle,
      message: l10n.cancelReasonMessage,
      choices: [
        for (final label in [
          l10n.cancelReasonChangedMind,
          l10n.cancelReasonMistake,
          l10n.cancelReasonBetterPrice,
          l10n.cancelReasonTooSlow,
          l10n.cancelReasonWrongOption,
        ])
          DsSheetChoice(value: label, label: label),
        DsSheetChoice(value: skip, label: l10n.cancelReasonSkip),
      ],
    );
    if (reason == null || !context.mounted) return;

    final confirmed = await DsDialog.confirm(
      context,
      title: context.l10n.orderCancelTitle,
      message: context.l10n.orderCancelBody,
      confirmLabel: context.l10n.orderCancelConfirm,
      cancelLabel: context.l10n.orderCancelKeep,
      destructive: true,
    );
    if (confirmed) {
      await notifier.cancel(reason: reason == skip ? null : reason);
    }
  }

  Widget _section(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.only(bottom: DsSpacing.sm),
    child: Text(
      title,
      style: context.dsText.tileTitle.bold.tint(context.dsColors.onSurface),
    ),
  );

  Widget _kv(BuildContext context, String name, String phone) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(
        name,
        style: context.dsText.body.semibold.tint(context.dsColors.onSurface),
      ),
      Text(
        phone,
        style: context.dsText.body.tint(context.dsColors.onSurfaceVariant),
      ),
    ],
  );

  Widget _money(
    BuildContext context,
    String label,
    Money value, {
    bool emphasize = false,
  }) {
    final colors = context.dsColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: DsSpacing.xxs),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: context.dsText.body
                .tint(emphasize ? colors.onSurface : colors.onSurfaceVariant)
                .copyWith(
                  fontWeight: emphasize
                      ? DsTypography.bold
                      : DsTypography.regular,
                ),
          ),
          Text(
            value.format(),
            style: context.dsText.body
                .tint(emphasize ? colors.primary : colors.onSurface)
                .copyWith(
                  fontWeight: emphasize
                      ? DsTypography.bold
                      : DsTypography.medium,
                ),
          ),
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item});
  final OrderItemLine item;

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: DsSpacing.xs),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(DsRadius.sm),
            child: SizedBox(
              width: 44,
              height: 44,
              child: item.image != null
                  ? AuthorizedMediaImage(
                      url: item.image!,
                      variantWidth: MediaVariants.thumbnail,
                    )
                  : Container(color: colors.surfaceVariant),
            ),
          ),
          const SizedBox(width: DsSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.dsText.body.tint(colors.onSurface),
                ),
                Text(
                  '${item.variantName != null ? '${item.variantName} · ' : ''}x${item.quantity}',
                  style: context.dsText.bodySmall.tint(colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Text(
            item.lineTotal.format(),
            style: context.dsText.body.semibold.tint(colors.onSurface),
          ),
        ],
      ),
    );
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline({required this.events, required this.sellerNames});

  final List<OrderEvent> events;

  /// Parcel id → boutique, for an order split across several.
  final Map<String, String> sellerNames;

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;
    final l10n = context.l10n;
    // l10n-ignore: an intl date pattern, rendered in the reader's locale
    final when = DateFormat('d MMM · h:mm a', l10n.localeName);
    String stamp(DateTime at) => toWesternDigits(when.format(at.toLocal()));

    return SurfaceCard(
      child: Column(
        children: [
          for (var i = 0; i < events.length; i++)
            _step(
              context,
              event: events[i],
              isLatest: i == events.length - 1,
              isLast: i == events.length - 1,
              stamp: stamp(events[i].createdAt),
              colors: colors,
              l10n: l10n,
            ),
        ],
      ),
    );
  }

  Widget _step(
    BuildContext context, {
    required OrderEvent event,
    required bool isLatest,
    required bool isLast,
    required String stamp,
    required DsColorScheme colors,
    required AppLocalizations l10n,
  }) {
    final seller = sellerNames[event.sellerOrderId];
    final description = l10n.orderEventDescription(event);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The rail: the latest step is filled, the ones behind it are
          // rings, so where the order stands reads at a glance.
          SizedBox(
            width: DsSpacing.md,
            child: Column(
              children: [
                Container(
                  width: isLatest ? 12 : 10,
                  height: isLatest ? 12 : 10,
                  margin: const EdgeInsets.only(top: DsSpacing.xxs),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isLatest ? colors.primary : colors.surface,
                    border: Border.all(color: colors.primary, width: 2),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(width: 2, color: colors.border),
                  ),
              ],
            ),
          ),
          const SizedBox(width: DsSpacing.md),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : DsSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n.orderEventTitle(event),
                          style: context.dsText.body.semibold.tint(
                            isLatest ? colors.onSurface : colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (isLatest)
                        DsBadge(
                          label: l10n.orderTimelineNow,
                          tone: DsBadgeTone.primary,
                        ),
                    ],
                  ),
                  if (description != null)
                    Text(
                      description,
                      style: context.dsText.bodySmall.tint(
                        colors.onSurfaceVariant,
                      ),
                    ),
                  DsGaps.vXxs,
                  Text(
                    seller == null ? stamp : '$stamp · $seller',
                    style: context.dsText.caption,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One seller's parcel: its own status, its own lines, its own tracking, and
/// its own way of reaching the boutique that packed it.
class _ParcelCard extends StatelessWidget {
  const _ParcelCard({required this.parcel, required this.orderId});

  final SellerOrder parcel;
  final String orderId;

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  parcel.sellerName,
                  style: context.dsText.body.semibold.tint(colors.onSurface),
                ),
              ),
              OrderStatusChip.parcel(parcel.status),
            ],
          ),
          Text(
            parcel.number,
            style: context.dsText.bodySmall.tint(colors.onSurfaceVariant),
          ),
          const SizedBox(height: DsSpacing.sm),
          for (final item in parcel.items) ...[
            _ItemRow(item: item),
            // Once it is in her hands: the review counts as a verified
            // purchase, because it is written from the order it came in.
            if (parcel.deliveredAt != null && item.productId != null)
              _RateItemAction(productId: item.productId!, orderId: orderId),
          ],
          if (parcel.shipment != null) ...[
            const Divider(height: DsSpacing.lg),
            // Q64 — «تتبع الشحنة للزبونة». The row already carried the code;
            // making it the way *into* the tracking screen is what turns a
            // number she cannot use into the thing she opens.
            InkWell(
              borderRadius: BorderRadius.circular(DsRadius.sm),
              onTap: () => context.push(
                RoutePaths.shipmentTrackingOf(parcel.shipment!.trackingCode),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: DsSpacing.xxs),
                child: Row(
                  children: [
                    Icon(
                      Icons.local_shipping_outlined,
                      size: 16,
                      color: colors.primary,
                    ),
                    const SizedBox(width: DsSpacing.xs),
                    Expanded(
                      child: Text(
                        '${context.l10n.trackingCode} ${parcel.shipment!.trackingCode}',
                        style: context.dsText.bodySmall.semibold.tint(
                          colors.primary,
                        ),
                      ),
                    ),
                    OrderStatusChip.raw(parcel.shipment!.status),
                    Icon(
                      Icons.chevron_left_rounded,
                      size: 18,
                      color: colors.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
            if (parcel.shipment!.handoverCode != null) ...[
              const SizedBox(height: DsSpacing.xs),
              _HandoverCode(code: parcel.shipment!.handoverCode!),
            ],
            // Who is actually carrying it. Ohara hands a packed parcel to a
            // delivery company, and once it has left the boutique the two
            // things she needs are that company's name and its own number for
            // her box — the number she quotes if she rings them.
            if (parcel.shipment!.carrier != null) ...[
              const SizedBox(height: DsSpacing.xxs),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: DsSpacing.xxs),
                child: Row(
                  children: [
                    Icon(
                      Icons.business_outlined,
                      size: 16,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: DsSpacing.xs),
                    Expanded(
                      child: Text(
                        '${context.l10n.deliveryCarrier}: '
                        '${parcel.shipment!.carrier!.name}',
                        style: context.dsText.bodySmall.tint(
                          colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (parcel.shipment!.carrier!.trackingNumber != null)
                Padding(
                  padding: const EdgeInsets.only(right: DsSpacing.lg),
                  child: Text(
                    '${context.l10n.deliveryCarrierTracking} '
                    '${parcel.shipment!.carrier!.trackingNumber}',
                    style: context.dsText.bodySmall.tint(
                      colors.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ],
          if (parcel.cancellationReason != null) ...[
            const SizedBox(height: DsSpacing.xs),
            Text(
              parcel.cancellationReason!,
              style: context.dsText.bodySmall.tint(colors.errorInk),
            ),
          ],
          const SizedBox(height: DsSpacing.md),
          // Scoped to this parcel, not to the order: a two-seller order has
          // two boutiques to ask, and «أين طلبي؟» only makes sense addressed
          // to the one who is holding it.
          MessageSellerButton(
            label: context.l10n.messageSellerAboutOrder,
            variant: DsButtonVariant.tonal,
            size: DsButtonSize.sm,
            request: ChatStartRequest.order(sellerOrderId: parcel.id),
            // The parcel rides along as a forwarded card, so the boutique
            // knows which order she means before reading a word.
            aboutOrder: ChatOrderRef(
              id: parcel.id,
              sellerOrderId: parcel.id,
              number: parcel.number,
              status: parcel.status.wire,
              itemsCount: parcel.items.length,
              title: parcel.items.firstOrNull?.title,
              imageUrl: parcel.items.firstOrNull?.image,
            ),
          ),
          // Q56 P1 — the way into a return, which the seller's desk has been
          // waiting for since the module shipped. Offered once the parcel is
          // delivered and no earlier; whether anything in it may actually go
          // back is the server's answer, given on the screen this opens rather
          // than guessed at here.
          if (parcel.deliveredAt != null) ...[
            const SizedBox(height: DsSpacing.xs),
            DsButton(
              label: context.l10n.returnRequestAction,
              variant: DsButtonVariant.secondary,
              size: DsButtonSize.sm,
              icon: Icons.assignment_return_outlined,
              onPressed: () =>
                  context.push(RoutePaths.returnRequestOf(parcel.id)),
            ),
          ],
        ],
      ),
    );
  }
}

/// «قيّمي القطعة» under a delivered line — or «قيّمتيها» once she has.
///
/// Asks the server whether she may, rather than guessing: a review already
/// written, or a piece the platform will not take a review on, shows nothing
/// to tap.
class _RateItemAction extends ConsumerWidget {
  const _RateItemAction({required this.productId, required this.orderId});

  final String productId;
  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eligibility = ref.watch(productReviewEligibilityProvider(productId));
    final value = eligibility.value;
    if (value == null) return const SizedBox.shrink();
    final colors = context.dsColors;

    if (value.myReview != null) {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.check_circle_rounded,
              size: DsSizes.iconXs,
              color: colors.primary,
            ),
            DsGaps.hXxs,
            Text(
              context.l10n.orderItemRated,
              style: context.dsText.caption.tint(colors.primary),
            ),
          ],
        ),
      );
    }
    if (!value.canReview) return const SizedBox.shrink();

    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: DsButton(
        label: context.l10n.orderRateItem,
        icon: Icons.star_outline_rounded,
        variant: DsButtonVariant.tonal,
        size: DsButtonSize.sm,
        isExpanded: false,
        onPressed: () => showReviewComposer(
          context: context,
          askFit: true,
          onSubmit: (draft) => ref
              .read(reputationActionsProvider)
              .submitProductReview(
                productId: productId,
                orderId: orderId,
                rating: draft.rating,
                title: draft.title,
                body: draft.body,
                fit: draft.fit,
              ),
        ),
      ),
    );
  }
}

/// «التوصيل المتوقع» — or, once that has passed, an apology and a way to ask.
class _DeliveryWindowCard extends StatelessWidget {
  const _DeliveryWindowCard({required this.window, required this.orderNumber});

  final DeliveryWindow window;
  final String orderNumber;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.dsColors;
    // l10n-ignore: an intl date pattern, rendered in the reader's locale
    final day = DateFormat('EEEE d MMMM', l10n.localeName);
    String format(DateTime date) => toWesternDigits(day.format(date));
    final sameDay = DateUtils.isSameDay(window.from, window.to);

    return SurfaceCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            window.late ? Icons.schedule_rounded : Icons.local_shipping_outlined,
            size: DsSizes.iconMd,
            color: window.late ? colors.warning : colors.primary,
          ),
          DsGaps.hSm,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  window.late ? l10n.orderEtaLate : l10n.orderEtaTitle,
                  style: context.dsText.body.semibold.tint(colors.onSurface),
                ),
                DsGaps.vXxs,
                Text(
                  window.late
                      ? l10n.orderEtaLateBody
                      : sameDay
                      ? l10n.orderEtaOn(format(window.to))
                      : l10n.orderEtaBetween(
                          format(window.from),
                          format(window.to),
                        ),
                  style: context.dsText.bodySmall.tint(colors.onSurfaceVariant),
                ),
                if (window.late) ...[
                  DsGaps.vSm,
                  DsButton(
                    label: l10n.supportContactAction,
                    icon: Icons.support_agent_rounded,
                    variant: DsButtonVariant.tonal,
                    size: DsButtonSize.sm,
                    isExpanded: false,
                    onPressed: () => context.push(
                      RoutePaths.supportNewAboutOrder(orderNumber),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Puts the order back in her bag, and tells her how much of it made it.
class _ReorderAction extends ConsumerWidget {
  const _ReorderAction({required this.notifier, required this.isActing});

  final OrderDetailNotifier notifier;
  final bool isActing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PrimaryButton(
      label: context.l10n.orderReorder,
      icon: Icons.replay_rounded,
      isLoading: isActing,
      onPressed: isActing ? null : () => _reorder(context, ref),
    );
  }

  Future<void> _reorder(BuildContext context, WidgetRef ref) async {
    final outcome = await notifier.reorder();
    // A failure is already on the state, and the screen shows it.
    if (outcome == null || !context.mounted) return;
    final l10n = context.l10n;
    if (outcome.nothingAdded) {
      DsSnackbar.error(context, l10n.orderReorderNone);
      return;
    }
    // The basket changed on the server; the badge and the cart screen read
    // the cart feature's copy, so it is the one refreshed.
    await ref.read(cartNotifierProvider.notifier).refresh();
    if (!context.mounted) return;
    DsSnackbar.success(
      context,
      outcome.partial
          ? l10n.orderReorderPartial(
              outcome.addedLines,
              outcome.addedLines + outcome.skippedLines,
            )
          : l10n.orderReorderAdded(outcome.addedLines),
    );
    unawaited(context.push(RoutePaths.cart));
  }
}

/// The way into the order's documents (Q51).
class _InvoicesAction extends StatelessWidget {
  const _InvoicesAction({required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;

    return InkWell(
      borderRadius: BorderRadius.circular(DsRadius.lg),
      onTap: () => context.push(RoutePaths.orderInvoicesOf(orderId)),
      child: Container(
        padding: const EdgeInsets.all(DsSpacing.md),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(DsRadius.lg),
          border: Border.all(color: colors.border.withValues(alpha: 0.5)),
        ),
        child: Row(
          children: [
            Icon(Icons.receipt_long_rounded, size: 20, color: colors.primary),
            const SizedBox(width: DsSpacing.sm),
            Expanded(
              child: Text(
                context.l10n.invoices,
                style: context.dsText.body.semibold.tint(colors.onSurface),
              ),
            ),
            Icon(
              Icons.chevron_left_rounded,
              size: 20,
              color: colors.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

/// The four digits she gives the person at her door — the proof that the
/// parcel reached her, so nobody can mark it delivered when it did not.
class _HandoverCode extends StatelessWidget {
  const _HandoverCode({required this.code});

  final String code;

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(DsSpacing.sm),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(DsRadius.md),
      ),
      child: Row(
        children: [
          Icon(Icons.verified_user_outlined, size: 20, color: colors.primary),
          const SizedBox(width: DsSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.orderHandoverCodeTitle,
                  style: context.dsText.bodySmall.semibold.tint(colors.onSurface),
                ),
                Text(
                  context.l10n.orderHandoverCodeBody,
                  style: context.dsText.caption.tint(colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(width: DsSpacing.sm),
          // Left-to-right whatever the page direction, so the digits read in
          // the order she says them.
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              code,
              style: context.dsText.sectionTitle.semibold
                  .tint(colors.primary)
                  .copyWith(letterSpacing: 4),
            ),
          ),
        ],
      ),
    );
  }
}
