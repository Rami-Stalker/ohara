import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/result/result.dart';
import 'package:ohara/features/market/domain/entities/market.dart';
import 'package:ohara/features/market/presentation/providers/market_providers.dart';

/// Who a drop is for, as the server spells it.
enum DropAudienceChoice {
  earlyAccess('EARLY_ACCESS'),
  everyone('EVERYONE'),
  inviteOnly('INVITE_ONLY');

  const DropAudienceChoice(this.wire);
  final String wire;
}

/// When it opens.
enum DropStartChoice {
  soon(Duration(hours: 1)),
  tomorrow(Duration(days: 1)),
  inThreeDays(Duration(days: 3));

  const DropStartChoice(this.after);
  final Duration after;
}

/// How long the invited see it before everybody else does.
const dropEarlyAccessLead = Duration(hours: 24);

/// The times a drop is created with, from what she picked and the clock.
///
/// Early access never begins in the past — a drop opening within the hour
/// lets the invited in now — and the start is rounded to the quarter hour
/// the server's clock opens drops on, so «خلال ساعة» does not read 10:07.
({DateTime startsAt, DateTime? earlyAccessAt}) dropTimes(
  DropAudienceChoice audience,
  DropStartChoice start,
  DateTime now,
) {
  final raw = now.add(start.after);
  final startsAt = DateTime(
    raw.year,
    raw.month,
    raw.day,
    raw.hour,
    (raw.minute ~/ 15 + 1) * 15,
  );
  if (audience != DropAudienceChoice.earlyAccess) {
    return (startsAt: startsAt, earlyAccessAt: null);
  }
  final early = startsAt.subtract(dropEarlyAccessLead);
  return (startsAt: startsAt, earlyAccessAt: early.isBefore(now) ? now : early);
}

/// «أطلقيها» — turns a product worth launching into a scheduled drop with
/// its invitations built, in one sheet.
///
/// Resolves to the number of women invited, or null if she backed out.
Future<int?> showLaunchDropSheet(
  BuildContext context, {
  required DropCandidate candidate,
}) {
  return DsBottomSheet.show<int>(
    context,
    builder: (_) => _LaunchDropSheet(candidate: candidate),
  );
}

class _LaunchDropSheet extends ConsumerStatefulWidget {
  const _LaunchDropSheet({required this.candidate});

  final DropCandidate candidate;

  @override
  ConsumerState<_LaunchDropSheet> createState() => _LaunchDropSheetState();
}

class _LaunchDropSheetState extends ConsumerState<_LaunchDropSheet> {
  late final _title = TextEditingController(text: widget.candidate.title);
  DropAudienceChoice _audience = DropAudienceChoice.earlyAccess;
  DropStartChoice _start = DropStartChoice.tomorrow;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _launch() async {
    final title = _title.text.trim();
    final l10n = context.l10n;
    if (title.isEmpty) {
      setState(() => _error = l10n.marketLaunchTitleRequired);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final repository = ref.read(marketRepositoryProvider);
    final times = dropTimes(_audience, _start, DateTime.now());

    // Three steps, each on the server: the drop, who it is for, and the
    // schedule that opens it. A drop left as a draft by a failure later on
    // is visible in her list, where she can cancel it.
    final created = await repository.createDrop(
      title: title,
      audience: _audience.wire,
      startsAt: times.startsAt,
      earlyAccessAt: times.earlyAccessAt,
      productIds: [widget.candidate.productId],
    );
    final Drop drop;
    switch (created) {
      case Success(:final data):
        drop = data;
      case Error(:final failure):
        return _fail(failure.message);
    }
    final invited = await repository.buildDropAudience(drop.id);
    final int count;
    switch (invited) {
      case Success(:final data):
        count = data;
      case Error(:final failure):
        return _fail(failure.message);
    }
    final scheduled = await repository.setDropStatus(drop.id, 'SCHEDULED');
    if (scheduled case Error(:final failure)) return _fail(failure.message);

    ref
      ..invalidate(sellerDropsProvider)
      ..invalidate(dropCandidatesProvider);
    if (mounted) Navigator.of(context).pop(count);
  }

  void _fail(String message) {
    ref.invalidate(sellerDropsProvider);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.dsColors;
    String audienceLabel(DropAudienceChoice choice) => switch (choice) {
      DropAudienceChoice.earlyAccess => l10n.marketLaunchEarlyAccess,
      DropAudienceChoice.everyone => l10n.marketLaunchEveryone,
      DropAudienceChoice.inviteOnly => l10n.marketLaunchInviteOnly,
    };
    String audienceHint(DropAudienceChoice choice) => switch (choice) {
      DropAudienceChoice.earlyAccess => l10n.marketLaunchEarlyAccessHint,
      DropAudienceChoice.everyone => l10n.marketLaunchEveryoneHint,
      DropAudienceChoice.inviteOnly => l10n.marketLaunchInviteOnlyHint,
    };
    String startLabel(DropStartChoice choice) => switch (choice) {
      DropStartChoice.soon => l10n.marketLaunchSoon,
      DropStartChoice.tomorrow => l10n.marketLaunchTomorrow,
      DropStartChoice.inThreeDays => l10n.marketLaunchInThreeDays,
    };

    return DsSheetScaffold(
      title: l10n.marketLaunchTitle,
      subtitle: l10n.marketLaunchSubtitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          DsInputField(controller: _title, label: l10n.marketLaunchName),
          DsGaps.vLg,
          Text(l10n.marketLaunchWho, style: context.dsText.labelStrong),
          DsGaps.vSm,
          Wrap(
            spacing: DsSpacing.xs,
            runSpacing: DsSpacing.xs,
            children: [
              for (final choice in DropAudienceChoice.values)
                DsChip(
                  label: audienceLabel(choice),
                  selected: _audience == choice,
                  onTap: _busy ? null : () => setState(() => _audience = choice),
                ),
            ],
          ),
          DsGaps.vXs,
          Text(
            audienceHint(_audience),
            style: context.dsText.caption.tint(colors.onSurfaceVariant),
          ),
          DsGaps.vLg,
          Text(l10n.marketLaunchWhen, style: context.dsText.labelStrong),
          DsGaps.vSm,
          Wrap(
            spacing: DsSpacing.xs,
            runSpacing: DsSpacing.xs,
            children: [
              for (final choice in DropStartChoice.values)
                DsChip(
                  label: startLabel(choice),
                  selected: _start == choice,
                  onTap: _busy ? null : () => setState(() => _start = choice),
                ),
            ],
          ),
          if (_error != null) ...[
            DsGaps.vMd,
            DsInlineError(message: _error!),
          ],
          DsGaps.vLg,
          DsButton(
            label: l10n.marketDropAction,
            icon: Icons.rocket_launch_rounded,
            isLoading: _busy,
            onPressed: _busy ? null : _launch,
          ),
        ],
      ),
    );
  }
}
