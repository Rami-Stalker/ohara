import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/app_exception.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/platform/app_haptics.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/chat/domain/entities/chat_start_request.dart';
import 'package:ohara/features/chat/presentation/widgets/message_seller_button.dart';
import 'package:ohara/features/salons/domain/entities/appointment.dart';
import 'package:ohara/features/salons/presentation/providers/salons_providers.dart';
import 'package:ohara/features/salons/presentation/widgets/appointment_card.dart';
import 'package:ohara/features/salons/presentation/widgets/salon_labels.dart';

/// One booking, in full — and everything either side can do to it.
///
/// The same screen for the customer and for the salon. The server decides who
/// may do what (`can_cancel`, and the salon's own verbs are refused for anyone
/// but its owner), so the screen draws what it is told rather than deciding;
/// a client that adjudicated would eventually offer a button the API refuses.
class AppointmentDetailScreen extends ConsumerWidget {
  const AppointmentDetailScreen({super.key, required this.appointmentId});

  final String appointmentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final async = ref.watch(appointmentProvider(appointmentId));

    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(
        title: context.l10n.salonAppointmentDetails,
        onBack: () => context.canPop()
            ? context.pop()
            : context.go(RoutePaths.appointments),
      ),
      body: async.when(
        loading: () => const Center(child: DsLoadingIndicator()),
        error: (_, _) => DsErrorState(
          message: context.l10n.salonAppointmentLoadError,
          onRetry: () => ref.invalidate(appointmentProvider(appointmentId)),
        ),
        data: (appointment) => _Body(appointment: appointment),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.appointment});

  final Appointment appointment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final me = ref.watch(authNotifierProvider).user?.id;
    // The salon's own copy carries the customer block; hers does not. That is
    // how this screen knows which side is looking at it, without the client
    // deciding anything about permission.
    final isSalonView =
        appointment.customer != null && appointment.customer!.id != me;
    final when = appointment.startsAt.toLocal();

    return ListView(
      padding: const EdgeInsets.all(DsSpacing.lg),
      children: [
        Center(child: AppointmentStatusBadge(status: appointment.status)),
        DsGaps.vXs,
        Center(
          child: Text(
            SalonLabels.statusHint(context.l10n, appointment.status),
            style: context.dsText.cardSubtitle.tint(c.onSurfaceVariant),
          ),
        ),
        DsGaps.vLg,

        SurfaceCard(
          padding: const EdgeInsets.all(DsSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _Row(
                icon: Icons.spa_outlined,
                label: context.l10n.salonService,
                value: appointment.serviceName,
              ),
              _Row(
                icon: Icons.event_rounded,
                label: context.l10n.salonAppointment,
                value: SalonLabels.dateTime(context.l10n, when),
              ),
              _Row(
                icon: Icons.schedule_rounded,
                label: context.l10n.salonDuration,
                value: SalonLabels.duration(
                  context.l10n,
                  appointment.durationMinutes,
                ),
              ),
              _Row(
                icon: Icons.payments_outlined,
                label: context.l10n.salonPrice,
                value: context.l10n.salonPricePaidAtSalon(
                  appointment.price.format(),
                ),
              ),
              _Row(
                icon: Icons.confirmation_number_outlined,
                label: context.l10n.salonBookingNumber,
                value: appointment.reference,
              ),
              if (isSalonView && appointment.customer != null)
                _Row(
                  icon: Icons.person_outline_rounded,
                  label: context.l10n.salonCustomer,
                  value: appointment.customer!.name,
                ),
              if (appointment.atHome && appointment.address != null)
                _Row(
                  icon: Icons.home_outlined,
                  label: context.l10n.salonHomeService,
                  value: appointment.address!.oneLine,
                ),
            ],
          ),
        ),

        if (appointment.customerNote != null &&
            appointment.customerNote!.isNotEmpty) ...[
          DsGaps.vMd,
          _Note(
            title: context.l10n.salonCustomerNote,
            body: appointment.customerNote!,
          ),
        ],
        if (appointment.salonNote != null &&
            appointment.salonNote!.isNotEmpty) ...[
          DsGaps.vMd,
          _Note(
            title: context.l10n.salonSalonNote,
            body: appointment.salonNote!,
          ),
        ],

        if (appointment.status == AppointmentStatus.cancelled) ...[
          DsGaps.vMd,
          _Note(
            title: SalonLabels.cancelledBy(
              context.l10n,
              appointment.cancelledBy,
            ),
            body: appointment.cancellationReason ?? '',
            tone: c.error,
          ),
        ],

        DsGaps.vLg,

        // The salon owns its side of the conversation, and she owns hers.
        if (!isSalonView && appointment.salon?.owner != null)
          MessageSellerButton(
            label: context.l10n.salonMessageSalon,
            variant: DsButtonVariant.tonal,
            request: ChatStartRequest.peer(
              peerId: appointment.salon!.owner!.id,
            ),
          ),

        if (!isSalonView && appointment.salon != null) ...[
          DsGaps.vSm,
          DsButton(
            label: context.l10n.salonPage,
            icon: Icons.storefront_outlined,
            variant: DsButtonVariant.ghost,
            onPressed: () => unawaited(
              context.push(RoutePaths.salonOf(appointment.salon!.slug)),
            ),
          ),
        ],

        // The salon writes to her through the chat rather than telephoning
        // her: `serializePublicUser` strips the phone number on purpose, and
        // a booking is not a reason to hand a salon a woman's mobile.
        if (isSalonView && appointment.customer != null)
          MessageSellerButton(
            label: context.l10n.salonMessageCustomer,
            variant: DsButtonVariant.tonal,
            request: ChatStartRequest.peer(peerId: appointment.customer!.id),
          ),

        DsGaps.vLg,
        _Actions(appointment: appointment, isSalonView: isSalonView),
      ],
    );
  }
}

class _Actions extends ConsumerStatefulWidget {
  const _Actions({required this.appointment, required this.isSalonView});

  final Appointment appointment;
  final bool isSalonView;

  @override
  ConsumerState<_Actions> createState() => _ActionsState();
}

class _ActionsState extends ConsumerState<_Actions> {
  bool _busy = false;

  Appointment get appointment => widget.appointment;

  @override
  Widget build(BuildContext context) {
    final actions = <Widget>[];

    if (widget.isSalonView) {
      if (appointment.status == AppointmentStatus.pending) {
        actions.add(
          DsButton(
            label: context.l10n.salonConfirmBooking,
            isLoading: _busy,
            onPressed: () => _run(
              () =>
                  ref.read(appointmentActionsProvider).confirm(appointment.id),
              context.l10n.salonAppointmentConfirmed,
            ),
          ),
        );
      }
      // The same clock the server keeps: a visit is served once it has begun
      // (half an hour early at most), and missed only once its time has come.
      final now = DateTime.now();
      final canServe =
          appointment.status.isLive &&
          !now.isBefore(
            appointment.startsAt.subtract(salonEarlyServiceWindow),
          );
      final canMarkMissed =
          appointment.status.isLive && !now.isBefore(appointment.startsAt);
      if (canServe) {
        actions.addAll([
          DsGaps.vSm,
          DsButton(
            label: context.l10n.salonStatusHintCompleted,
            variant: DsButtonVariant.tonal,
            isLoading: _busy,
            onPressed: () => _run(
              () =>
                  ref.read(appointmentActionsProvider).complete(appointment.id),
              context.l10n.salonVisitRecorded,
            ),
          ),
        ]);
      }
      if (canMarkMissed) {
        actions.addAll([
          DsGaps.vSm,
          DsButton(
            label: context.l10n.salonMarkNoShow,
            variant: DsButtonVariant.ghost,
            isLoading: _busy,
            onPressed: () => _run(
              () => ref.read(appointmentActionsProvider).noShow(appointment.id),
              context.l10n.salonRecorded,
            ),
          ),
        ]);
      }
    }

    // Moving it is one atomic step on the server — the old hour is released
    // and the new one held together — so there is no cancel-and-rebook gap
    // in which someone else takes the slot.
    if (appointment.canReschedule) {
      if (actions.isNotEmpty) actions.add(DsGaps.vSm);
      actions.add(
        DsButton(
          label: context.l10n.salonChangeTime,
          icon: Icons.edit_calendar_rounded,
          variant: DsButtonVariant.tonal,
          isLoading: _busy,
          onPressed: _reschedule,
        ),
      );
    }

    // `can_cancel` is the server's answer, not the screen's guess.
    if (appointment.canCancel) {
      if (actions.isNotEmpty) actions.add(DsGaps.vSm);
      actions.add(
        DsButton(
          label: context.l10n.salonCancelAppointmentAction,
          variant: DsButtonVariant.ghost,
          isLoading: _busy,
          onPressed: _confirmCancel,
        ),
      );
    }

    if (appointment.canReview && !widget.isSalonView) {
      if (actions.isNotEmpty) actions.add(DsGaps.vSm);
      actions.add(
        DsButton(
          label: context.l10n.salonRateSalon,
          icon: Icons.star_rounded,
          isLoading: _busy,
          onPressed: _review,
        ),
      );
    }

    if (appointment.review != null) {
      actions.addAll([
        DsGaps.vSm,
        _Note(
          title: context.l10n.salonYourRating(
            appointment.review!.rating.toString(),
          ),
          body: appointment.review!.body ?? '',
        ),
      ]);
    }

    return Column(mainAxisSize: MainAxisSize.min, children: actions);
  }

  Future<void> _reschedule() async {
    final picked = await DsBottomSheet.show<DateTime>(
      context,
      builder: (_) => _RescheduleSheet(appointment: appointment),
    );
    if (picked == null || !mounted) return;
    await _run(
      () => ref.read(appointmentActionsProvider).reschedule(appointment.id, picked),
      widget.isSalonView ? context.l10n.salonMovedBySalon : context.l10n.salonMoveRequested,
    );
  }

  Future<void> _confirmCancel() async {
    final salon = appointment.salon;
    final hours = salon?.cancellationHours ?? 4;
    final late =
        appointment.startsAt.difference(DateTime.now()).inHours < hours;

    final confirmed = await DsDialog.confirm(
      context,
      title: context.l10n.salonCancelAppointmentTitle,
      // Late is said rather than hidden, and it is still allowed: a woman who
      // cannot come cannot come, and the salon needs to know which it was.
      message: late
          ? context.l10n.salonLateCancelConfirm(hours)
          : context.l10n.salonCancelConfirm,
      confirmLabel: context.l10n.salonCancelAppointmentAction,
      destructive: true,
    );
    if (!confirmed || !mounted) return;

    await _run(
      () => ref.read(appointmentActionsProvider).cancel(appointment.id),
      context.l10n.salonAppointmentCancelled,
    );
  }

  Future<void> _review() async {
    final rating = await showDialog<int>(
      context: context,
      builder: (context) => const _RatingDialog(),
    );
    if (rating == null || !mounted) return;

    await _run(
      () => ref
          .read(appointmentActionsProvider)
          .review(appointment.id, rating: rating),
      context.l10n.salonThanksForReview,
    );
  }

  Future<void> _run(Future<void> Function() action, String success) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      AppHaptics.confirm();
      DsSnackbar.success(context, success);
    } on AppException catch (error) {
      // The server's words: «غيّرتِ موعد هالحجز أكتر من مرة», "that time has
      // just been taken" — each tells her what to do next.
      if (!mounted) return;
      DsSnackbar.error(
        context,
        error.message.isNotEmpty ? error.message : context.l10n.salonActionFailed,
      );
    } catch (_) {
      if (!mounted) return;
      DsSnackbar.error(context, context.l10n.salonActionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

/// Stars, and nothing else.
///
/// The written review is optional and deliberately not asked for here: making
/// a woman type before she can rate is how a salon ends up with three reviews.
class _RatingDialog extends StatefulWidget {
  const _RatingDialog();

  @override
  State<_RatingDialog> createState() => _RatingDialogState();
}

class _RatingDialogState extends State<_RatingDialog> {
  int _rating = 5;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    return AlertDialog(
      backgroundColor: c.surface,
      title: Text(
        context.l10n.salonHowWasVisit,
        style: context.dsText.cardTitle.tint(c.onSurface),
      ),
      content: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var star = 1; star <= 5; star += 1)
            IconButton(
              tooltip: context.l10n.reviewsStarsCount(star),
              onPressed: () => setState(() => _rating = star),
              icon: Icon(
                star <= _rating
                    ? Icons.star_rounded
                    : Icons.star_border_rounded,
                size: 32,
                color: c.warning,
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.salonLater),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_rating),
          child: Text(context.l10n.salonSend),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: DsSpacing.xxs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: c.onSurfaceVariant),
          const SizedBox(width: DsSpacing.sm),
          Text(label, style: context.dsText.caption.tint(c.onSurfaceVariant)),
          const SizedBox(width: DsSpacing.sm),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: context.dsText.body.semibold.tint(c.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.title, required this.body, this.tone});

  final String title;
  final String body;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(DsSpacing.md),
      decoration: BoxDecoration(
        color: c.surfaceVariant,
        borderRadius: DsRadius.borderLg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: context.dsText.labelMedium.semibold.tint(tone ?? c.primary),
          ),
          if (body.isNotEmpty) ...[
            DsGaps.vXxs,
            Text(body, style: context.dsText.body.tint(c.onSurface)),
          ],
        ],
      ),
    );
  }
}

/// How early a salon may record a visit as served — the server's
/// `EARLY_SERVICE_MS`.
const salonEarlyServiceWindow = Duration(minutes: 30);

/// A new time for the same service: a strip of days, then that day's free
/// slots — both from the server, which counts this appointment's own hour as
/// free so she can move it by thirty minutes.
class _RescheduleSheet extends ConsumerStatefulWidget {
  const _RescheduleSheet({required this.appointment});

  final Appointment appointment;

  @override
  ConsumerState<_RescheduleSheet> createState() => _RescheduleSheetState();
}

class _RescheduleSheetState extends ConsumerState<_RescheduleSheet> {
  String? _date;
  DateTime? _slot;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final a = widget.appointment;
    final days = ref.watch(
      salonOpenDaysProvider(OpenDaysQuery(salonId: a.salonId, serviceId: a.serviceId)),
    );
    return DsSheetScaffold(
      title: l10n.salonChangeTime,
      subtitle: l10n.salonChangeTimeBody,
      footer: DsButton(
        label: l10n.salonMoveHere,
        onPressed: _slot == null ? null : () => Navigator.of(context).pop(_slot),
      ),
      child: days.when(
        loading: () => const Center(child: DsLoadingIndicator()),
        error: (_, _) => Text(l10n.salonWorkspaceLoadError),
        data: (open) {
          final usable = open.where((day) => day.slots > 0).toList();
          _date ??= usable.firstOrNull?.date;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: DsSpacing.xs,
                runSpacing: DsSpacing.xs,
                children: [
                  for (final day in usable)
                    DsChip(
                      label: SalonLabels.date(l10n, DateTime.parse(day.date)),
                      selected: _date == day.date,
                      onTap: () => setState(() {
                        _date = day.date;
                        _slot = null;
                      }),
                    ),
                ],
              ),
              DsGaps.vMd,
              if (_date == null)
                Text(l10n.salonNoFreeTimes, style: context.dsText.body.tint(c.onSurfaceVariant))
              else
                ref
                    .watch(
                      salonAvailabilityProvider(
                        AvailabilityQuery(salonId: a.salonId, serviceId: a.serviceId, date: _date!),
                      ),
                    )
                    .when(
                      loading: () => const Center(child: DsLoadingIndicator()),
                      error: (_, _) => Text(l10n.salonWorkspaceLoadError),
                      data: (slots) => Wrap(
                        spacing: DsSpacing.xs,
                        runSpacing: DsSpacing.xs,
                        children: [
                          for (final slot in slots)
                            DsChip(
                              label: SalonLabels.time(l10n, slot.startsAt.toLocal()),
                              selected: _slot == slot.startsAt,
                              onTap: () => setState(() => _slot = slot.startsAt),
                            ),
                        ],
                      ),
                    ),
            ],
          );
        },
      ),
    );
  }
}
