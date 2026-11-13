import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/experience/experience_labels.dart';
import 'package:ohara/core/experience/role_experience.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/shared/entities/user.dart';
import 'package:ohara/features/admin/domain/entities/admin_console_entity.dart';
import 'package:ohara/l10n/app_localizations.dart';

/// One place the jump palette can take her.
@immutable
class AdminJumpDestination {
  const AdminJumpDestination({
    required this.label,
    required this.icon,
    required this.path,
    this.alias = '',
    this.subtitle,
  });

  final String label;
  final IconData icon;
  final String path;

  /// A line under a record found by search: whose it is, what state it is in.
  final String? subtitle;

  /// A second name to match on — the destination's English identifier, so
  /// «finance» finds المالية on a keyboard that is not switched to Arabic.
  final String alias;
}

/// The console's destinations this operator may open, in rail order.
///
/// The same rule as the shell's rail: an empty permission set is "we were not
/// told", not "she may do nothing", and the server answers 403 for anything
/// she genuinely may not do.
List<AdminJumpDestination> adminJumpDestinations(
  Set<String> permissions,
  AppLocalizations l10n, {
  UserRole? role,
}) {
  return [
    for (final item in AppRoleExperience.admin.navigation)
      if (item.admits(permissions, role))
        AdminJumpDestination(
          label: item.labelOf(l10n),
          icon: item.icon,
          path: item.path,
          alias: item.label,
        ),
  ];
}

/// Records found by search, as places to jump to.
///
/// Each opens its section already searching for the record, so she lands on
/// the row rather than on the top of a queue. A hit from a section this
/// build does not route is dropped rather than sent nowhere.
List<AdminJumpDestination> adminSearchDestinations(List<AdminSearchHit> hits) {
  return [
    for (final hit in hits)
      if (_searchSections[hit.section] case (final path, final icon))
        AdminJumpDestination(
          label: hit.title,
          icon: icon,
          path: Uri(
            path: path,
            queryParameters: {'q': hit.query},
          ).toString(),
          subtitle: hit.subtitle,
        ),
  ];
}

const _searchSections = <String, (String, IconData)>{
  'users': (RoutePaths.adminUsers, Icons.person_outline_rounded),
  'orders': (RoutePaths.adminOrders, Icons.receipt_long_outlined),
  'products': (RoutePaths.adminProducts, Icons.checkroom_outlined),
  'support': (RoutePaths.adminSupport, Icons.support_agent_outlined),
};

/// Opens the palette: type a few letters of any section, press Enter, arrive.
///
/// Sixteen destinations in a rail are sixteen things to read; a field is one.
/// It goes through `go` like the rail does, so arriving here and arriving by
/// the rail leave the same history behind.
///
/// With [search], what she types is also asked of the server once it is long
/// enough to mean something — a phone number, an order number, a name — and
/// the records it finds are offered under the sections.
Future<void> showAdminJumpPalette(
  BuildContext context,
  List<AdminJumpDestination> destinations, {
  AdminRecordSearch? search,
}) {
  final router = GoRouter.of(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: DsColors.mediaScrim,
    transitionDuration: DsReducedMotion.duration(DsMotion.normal),
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: DsMotion.emphasized,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, -0.04),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
    pageBuilder: (dialogContext, _, _) => _JumpPalette(
      destinations: destinations,
      search: search,
      onChoose: (destination) {
        Navigator.of(dialogContext).pop();
        router.go(destination.path);
      },
    ),
  );
}

/// Asks the server for records matching what was typed.
typedef AdminRecordSearch =
    Future<List<AdminJumpDestination>> Function(String query);

/// Shorter than this is a section name being typed, not a record.
const _recordSearchMinLength = 3;

class _JumpPalette extends StatefulWidget {
  const _JumpPalette({
    required this.destinations,
    required this.onChoose,
    this.search,
  });

  final List<AdminJumpDestination> destinations;
  final ValueChanged<AdminJumpDestination> onChoose;
  final AdminRecordSearch? search;

  @override
  State<_JumpPalette> createState() => _JumpPaletteState();
}

class _JumpPaletteState extends State<_JumpPalette> {
  String _query = '';
  List<AdminJumpDestination> _records = const [];
  bool _searching = false;
  Timer? _debounce;

  /// Bumped per request, so a slow answer to «094» cannot overwrite the
  /// answer to «0944 123» that arrived before it.
  int _generation = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onChanged(String value) {
    setState(() => _query = value);
    final search = widget.search;
    if (search == null) return;
    _debounce?.cancel();
    final query = value.trim();
    if (query.length < _recordSearchMinLength) {
      _generation += 1;
      setState(() {
        _records = const [];
        _searching = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      final generation = ++_generation;
      setState(() => _searching = true);
      final found = await search(query);
      if (!mounted || generation != _generation) return;
      setState(() {
        _records = found;
        _searching = false;
      });
    });
  }

  List<AdminJumpDestination> get _matches {
    final query = _fold(_query);
    if (query.isEmpty) return widget.destinations;
    return widget.destinations
        .where(
          (d) =>
              _fold(d.label).contains(query) || _fold(d.alias).contains(query),
        )
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.console;
    final l10n = context.l10n;
    final matches = _matches;
    final rtl = Directionality.of(context) == TextDirection.rtl;

    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            DsSpacing.md,
            DsSpacing.massive,
            DsSpacing.md,
            DsSpacing.md,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: DsSizes.maxContentWidth),
            child: Material(
              color: palette.surface,
              borderRadius: DsRadius.borderXxl,
              clipBehavior: Clip.antiAlias,
              elevation: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: DsRadius.borderXxl,
                  border: Border.all(color: palette.line),
                  boxShadow: palette.shadow,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: DsSpacing.paddingMd,
                      child: TextField(
                        autofocus: true,
                        textInputAction: TextInputAction.go,
                        style: context.dsText.bodyLarge.tint(palette.ink),
                        decoration: InputDecoration(
                          hintText: l10n.adminCourtJumpHint,
                          prefixIcon: Icon(
                            Icons.travel_explore_rounded,
                            color: palette.primary,
                          ),
                        ),
                        onChanged: _onChanged,
                        onSubmitted: (_) {
                          // A section first; failing that, the first record.
                          if (matches.isNotEmpty) {
                            widget.onChoose(matches.first);
                          } else if (_records.isNotEmpty) {
                            widget.onChoose(_records.first);
                          }
                        },
                      ),
                    ),
                    Divider(height: DsSizes.dividerThickness, color: palette.line),
                    Flexible(
                      child: matches.isEmpty && _records.isEmpty
                          ? Padding(
                              padding: DsSpacing.paddingXl,
                              child: _searching
                                  ? const Center(child: DsLoadingIndicator())
                                  : Text(
                                      l10n.adminCourtJumpEmpty,
                                      textAlign: TextAlign.center,
                                      style: context.dsText.body.tint(
                                        palette.muted,
                                      ),
                                    ),
                            )
                          : ListView(
                              shrinkWrap: true,
                              padding: const EdgeInsets.symmetric(
                                vertical: DsSpacing.xs,
                              ),
                              children: [
                                for (final (index, destination)
                                    in matches.indexed)
                                  _tile(
                                    context,
                                    destination,
                                    // The first match is what Enter opens,
                                    // so it is the one drawn as chosen.
                                    chosen: index == 0 && _query.isNotEmpty,
                                    rtl: rtl,
                                  ),
                                if (_records.isNotEmpty || _searching) ...[
                                  Padding(
                                    padding: const EdgeInsetsDirectional.fromSTEB(
                                      DsSpacing.md,
                                      DsSpacing.sm,
                                      DsSpacing.md,
                                      DsSpacing.xs,
                                    ),
                                    child: Text(
                                      l10n.adminJumpRecords,
                                      style: context.dsText.overline.tint(
                                        palette.muted,
                                      ),
                                    ),
                                  ),
                                  if (_searching && _records.isEmpty)
                                    const Padding(
                                      padding: DsSpacing.paddingMd,
                                      child: Center(
                                        child: DsLoadingIndicator(),
                                      ),
                                    ),
                                  for (final (index, record)
                                      in _records.indexed)
                                    _tile(
                                      context,
                                      record,
                                      chosen: matches.isEmpty && index == 0,
                                      rtl: rtl,
                                    ),
                                ],
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    AdminJumpDestination destination, {
    required bool chosen,
    required bool rtl,
  }) {
    final palette = context.console;
    final subtitle = destination.subtitle;
    return ListTile(
      dense: true,
      selected: chosen,
      selectedTileColor: palette.primarySoft,
      leading: Icon(destination.icon, color: palette.primary),
      title: Text(
        destination.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.dsText.bodyStrong.tint(palette.ink),
      ),
      subtitle: subtitle == null || subtitle.isEmpty
          ? null
          : Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.dsText.caption.tint(palette.muted),
            ),
      trailing: Icon(
        rtl ? Icons.north_west_rounded : Icons.north_east_rounded,
        size: DsSizes.iconXs,
        color: palette.muted,
      ),
      onTap: () => widget.onChoose(destination),
    );
  }
}

/// Folds a name for matching: case, Arabic diacritics and the letters people
/// type interchangeably (أ إ آ ا, ة ه, ى ي) all compare equal, so «الاشراف»
/// finds «الإشراف».
String _fold(String value) {
  final lower = value.toLowerCase().trim();
  final buffer = StringBuffer();
  for (final rune in lower.runes) {
    // Tashkeel and the tatweel carry no meaning for a search.
    if ((rune >= 0x064B && rune <= 0x065F) || rune == 0x0640) continue;
    buffer.writeCharCode(switch (rune) {
      0x0623 || 0x0625 || 0x0622 => 0x0627,
      0x0629 => 0x0647,
      0x0649 => 0x064A,
      _ => rune,
    });
  }
  return buffer.toString();
}
