import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/experience/experience_labels.dart';
import 'package:ohara/core/experience/role_experience.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/platform/app_haptics.dart';
import 'package:ohara/core/router/open_route.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/router/tab_reselect.dart';
import 'package:ohara/core/sync/outbox_providers.dart';
import 'package:ohara/features/cart/presentation/providers/cart_providers.dart';
import 'package:ohara/features/experience/presentation/providers/role_experience_provider.dart';
import 'package:ohara/features/social/presentation/widgets/create_sheet.dart';

class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _go(BuildContext context, WidgetRef ref, RoleNavigationItem item) {
    final branchIndex = _branchIndexForPath(item.path);
    if (branchIndex == null) {
      context.go(item.path);
      return;
    }
    final reselected = branchIndex == navigationShell.currentIndex;
    navigationShell.goBranch(branchIndex, initialLocation: reselected);
    // `goBranch` pops the branch to its root, which is the right half of the
    // answer. The other half — scrolling the page she is on back to the top —
    // only the page can do, so the tap is announced and Home listens.
    if (reselected) {
      ref.read(tabReselectProvider(branchIndex).notifier).state++;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Holds the drain alive for the life of the shell. Nothing else watches
    // it, and a queue that only drains when a screen happens to ask would sit
    // full for exactly as long as she is not looking at the right screen.
    ref.watch(outboxDrainProvider);

    final experience = ref.watch(roleExperienceProvider);
    final path = GoRouterState.of(context).uri.path;
    final destinations = experience.visibleNavigation.toList(growable: false);
    final selectedIndex = _selectedIndex(destinations, path);
    final actions = experience.visibleQuickActions.toList(growable: false);
    final action = actions.isEmpty ? null : actions.first;

    return switch (experience.role) {
      // The salon and rental apps use the business frame with their own
      // tabs and their own name under the wordmark; no quick action, because
      // each tab carries its own primary button.
      ExperienceRole.salon || ExperienceRole.rental => _SellerProductShell(
        navigationShell: navigationShell,
        destinations: destinations,
        selectedIndex: selectedIndex,
        brandIcon: experience.visualIdentity.icon,
        brandSubtitle: experience.role == ExperienceRole.salon
            ? context.l10n.salonAppName
            : context.l10n.rentalAppName,
        onSelected: (index) => _go(context, ref, destinations[index]),
      ),
      ExperienceRole.seller => _SellerProductShell(
        navigationShell: navigationShell,
        destinations: destinations,
        selectedIndex: selectedIndex,
        quickAction: action,
        onSelected: (index) => _go(context, ref, destinations[index]),
        // Pushed, not replaced: «منتج جديد» is a place she comes back from,
        // and `go` left its back arrow with nothing under it.
        onQuickAction: action == null
            ? null
            : () => openRoute(context, action.path),
      ),
      ExperienceRole.admin => _AdminFallbackShell(
        navigationShell: navigationShell,
        destinations: destinations,
        selectedIndex: selectedIndex,
        onSelected: (index) => _go(context, ref, destinations[index]),
      ),
      ExperienceRole.buyer => _CustomerProductShell(
        navigationShell: navigationShell,
        destinations: destinations,
        selectedIndex: selectedIndex,
        // The two long pages she reads rather than navigates: the bar steps
        // aside while she scrolls them, so the looks get the whole screen.
        autoHide: path == RoutePaths.home || path == RoutePaths.profile,
        onSelected: (index) => _go(context, ref, destinations[index]),
      ),
    };
  }

  int _selectedIndex(List<RoleNavigationItem> destinations, String path) {
    final index = destinations.indexWhere(
      (item) => path == item.path || path.startsWith('${item.path}/'),
    );
    return index < 0 ? 0 : index;
  }

  /// Which stack in the shell a destination lives in.
  ///
  /// It mirrors the branch order in the router by hand, so the two must be
  /// edited together — and were not, the last time the seller's tabs changed.
  /// A path with no branch is pushed instead, which is the right answer for
  /// every screen that is a destination but not a tab.
  int? _branchIndexForPath(String path) => switch (path) {
    RoutePaths.home => 0,
    RoutePaths.search => 1,
    RoutePaths.closet => 2,
    RoutePaths.profile => 3,
    RoutePaths.sellerDashboard => 4,
    RoutePaths.myProducts => 5,
    RoutePaths.sellerOrders => 6,
    RoutePaths.sellerAnalytics => 7,
    RoutePaths.sellerStore => 8,
    RoutePaths.salonWorkspace => 9,
    RoutePaths.salonQueue => 10,
    RoutePaths.salonServicesEditor => 11,
    RoutePaths.salonReviews => 12,
    RoutePaths.salonAccount => 13,
    RoutePaths.rentalWorkspace => 14,
    RoutePaths.rentalQueue => 15,
    RoutePaths.rentalWardrobe => 16,
    RoutePaths.rentalReviews => 17,
    RoutePaths.rentalAccount => 18,
    _ => null,
  };
}

class _CustomerProductShell extends StatefulWidget {
  const _CustomerProductShell({
    required this.navigationShell,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    this.autoHide = false,
  });

  final StatefulNavigationShell navigationShell;
  final List<RoleNavigationItem> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// Whether scrolling the page folds the bar away into a single button.
  final bool autoHide;

  @override
  State<_CustomerProductShell> createState() => _CustomerProductShellState();
}

class _CustomerProductShellState extends State<_CustomerProductShell>
    with SingleTickerProviderStateMixin {
  /// The rail's content height, measured. Starts at the floor so the first
  /// frame is already roughly right, and settles on the truth one frame later
  /// — which matters because the bar grows with the system text size.
  final _railHeight = ValueNotifier<double>(_MorphingBar.railFloor);

  /// The bar folded into its glass circle.
  final _collapsed = ValueNotifier<bool>(false);

  /// 0 is the full rail, 1 is the circle. One controller drives every part of
  /// the morph — width, height, corners, glass, contents — so they can never
  /// drift out of step, and reversing half way through is seamless.
  late final AnimationController _morph = AnimationController(
    vsync: this,
    duration: _MorphingBar.foldDuration,
    reverseDuration: _MorphingBar.unfoldDuration,
  );

  /// Which way she is dragging the page, from the last user scroll.
  ScrollDirection _direction = ScrollDirection.idle;

  @override
  void initState() {
    super.initState();
    _collapsed.addListener(_syncMorph);
  }

  @override
  void didUpdateWidget(covariant _CustomerProductShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Another tab, or a page that does not fold it: the bar comes back.
    if (!widget.autoHide || oldWidget.selectedIndex != widget.selectedIndex) {
      _collapsed.value = false;
    }
  }

  @override
  void dispose() {
    _collapsed.removeListener(_syncMorph);
    _morph.dispose();
    _railHeight.dispose();
    _collapsed.dispose();
    super.dispose();
  }

  void _syncMorph() {
    // Reduced motion: the bar still folds, it just does not travel.
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_collapsed.value) {
      still ? _morph.value = 1 : _morph.forward();
    } else {
      still ? _morph.value = 0 : _morph.reverse();
    }
  }

  /// Folds the bar when she scrolls down into the page, and brings it back
  /// when she is at the top again. Scrolling up alone does not bring it back:
  /// that is the gesture of someone still reading, and the circle is there.
  bool _onScroll(ScrollNotification notification) {
    if (!widget.autoHide) return false;
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return false;
    // The direction is announced once, as the drag begins — usually still
    // at the top — so it is remembered and acted on as the page moves.
    if (notification is UserScrollNotification) {
      _direction = notification.direction;
    }
    if (metrics.pixels <= metrics.minScrollExtent + 24) {
      _collapsed.value = false;
    } else if (notification is ScrollUpdateNotification &&
        _direction == ScrollDirection.reverse &&
        metrics.pixels > 120 &&
        metrics.maxScrollExtent > 320) {
      _collapsed.value = true;
    }
    return false;
  }

  void _restore() {
    AppHaptics.selection();
    _collapsed.value = false;
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final selected = widget.destinations.isEmpty
        ? null
        : widget.destinations[widget.selectedIndex.clamp(
            0,
            widget.destinations.length - 1,
          )];
    return Scaffold(
      extendBody: true,
      backgroundColor: context.dsColors.background,
      body: Stack(
        children: [
          const CustomerBackdrop(),
          // The page is drawn under the glass rail on purpose; this is what
          // stops its *content* ending up under it. See [BottomBarInset].
          // Folded, only the small circle needs the room.
          ListenableBuilder(
            listenable: Listenable.merge([_railHeight, _collapsed]),
            builder: (context, child) => BottomBarInset(
              height:
                  (_collapsed.value
                      ? _MorphingBar.circleExtent
                      : _railHeight.value) +
                  DsSpacing.sm +
                  bottomInset,
              child: child!,
            ),
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: widget.navigationShell,
            ),
          ),
        ],
      ),
      // No docked action: the buyer's only quick action is Search, which is
      // already a tab. A floating button duplicating a tab and half-covering
      // the bar was the single ugliest thing on the screen.
      bottomNavigationBar: _MorphingBar(
        morph: _morph,
        collapsed: _collapsed,
        railHeight: _railHeight,
        collapsedIcon: selected?.selectedIcon ?? Icons.menu_rounded,
        onRestore: _restore,
        rail: _CustomerNavigationBar(
          destinations: widget.destinations,
          selectedIndex: widget.selectedIndex,
          onSelected: widget.onSelected,
        ),
      ),
    );
  }
}

/// The buyer's bar as one piece of glass that shrinks into a circle.
///
/// It used to sink off the bottom of the screen while a separate button rose
/// in its place — two things swapping, never one thing changing. Now the rail
/// itself draws in from both ends and down to a 52dp circle in the middle,
/// its glass thinning as it goes until it is barely there over the page; the
/// tabs fade out early in the fold and the current tab's icon fades in late.
/// A tap on the circle pulls it back out the same way.
///
/// The slot keeps the rail's full height throughout, so the page's insets do
/// not change on every frame of the animation — only the drawing does.
class _MorphingBar extends StatelessWidget {
  const _MorphingBar({
    required this.morph,
    required this.collapsed,
    required this.railHeight,
    required this.collapsedIcon,
    required this.onRestore,
    required this.rail,
  });

  final Animation<double> morph;
  final ValueNotifier<bool> collapsed;
  final ValueNotifier<double> railHeight;
  final IconData collapsedIcon;
  final VoidCallback onRestore;
  final Widget rail;

  static const double circleExtent = 52;
  static const double railFloor = 68;
  static const Duration foldDuration = Duration(milliseconds: 420);
  static const Duration unfoldDuration = DsMotion.moderate;

  /// How opaque the glass is, full rail and folded circle. Folded, it is
  /// little more than a tint and a hairline over the page.
  static const double _railGlass = 0.86;
  static const double _circleGlass = 0.30;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final label = context.l10n.navShowBar;

    // The rail is built once and only re-laid-out, never rebuilt, while the
    // frame around it animates.
    final measuredRail = MeasuredHeight(
      onHeight: (height) => railHeight.value = height,
      child: rail,
    );

    return ValueListenableBuilder<double>(
      valueListenable: railHeight,
      builder: (context, fullHeight, _) => SizedBox(
        height: fullHeight + DsSpacing.sm + bottomInset,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            DsSpacing.md,
            0,
            DsSpacing.md,
            DsSpacing.sm + bottomInset,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final fullWidth = constraints.maxWidth;
              return AnimatedBuilder(
                animation: morph,
                builder: (context, _) {
                  final folding = morph.status == AnimationStatus.forward;
                  // Folding moves like something being tucked away — quick
                  // to start, settling softly. Unfolding overshoots a touch,
                  // the same spring the rest of the shell uses.
                  final t =
                      (folding || morph.status == AnimationStatus.completed
                              ? DsMotion.emphasized
                              : DsMotion.gentle)
                          .transform(morph.value);
                  final railFade = 1 - const Interval(0, 0.45).transform(t);
                  final iconFade = const Interval(
                    0.55,
                    1,
                    curve: Curves.easeOut,
                  ).transform(t);
                  final width = lerpDouble(fullWidth, circleExtent, t)!;
                  final height = lerpDouble(fullHeight, circleExtent, t)!;
                  final radius = lerpDouble(
                    DsRadius.xxxl,
                    circleExtent / 2,
                    t,
                  )!;
                  final borderRadius = BorderRadius.circular(radius);
                  final glass = lerpDouble(_railGlass, _circleGlass, t)!;
                  final shadow = 1 - t;

                  return Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      width: width,
                      height: height,
                      decoration: BoxDecoration(
                        borderRadius: borderRadius,
                        boxShadow: shadow <= 0
                            ? null
                            : [
                                BoxShadow(
                                  color: c.primary.withValues(
                                    alpha: 0.10 * shadow,
                                  ),
                                  blurRadius: 28,
                                  offset: const Offset(0, 12),
                                ),
                                BoxShadow(
                                  color: c.shadow.withValues(
                                    alpha: c.shadow.a * shadow,
                                  ),
                                  blurRadius: 16,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                      ),
                      child: ClipRRect(
                        borderRadius: borderRadius,
                        child: BackdropFilter(
                          filter: ImageFilter.blur(
                            sigmaX: DsBlur.heavy,
                            sigmaY: DsBlur.heavy,
                          ),
                          child: DecoratedBox(
                            position: DecorationPosition.foreground,
                            decoration: BoxDecoration(
                              borderRadius: borderRadius,
                              border: Border.all(
                                color: c.border.withValues(
                                  alpha: lerpDouble(0.7, 0.45, t)!,
                                ),
                              ),
                            ),
                            child: ColoredBox(
                              color: c.surfaceElevated.withValues(alpha: glass),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  // The tabs keep their full-width layout and
                                  // are clipped by the shrinking glass, so
                                  // nothing inside them squeezes or overflows
                                  // on the way down.
                                  // Opacity 0 skips painting, but the rail
                                  // stays laid out — so a text-size change
                                  // while folded is measured before she
                                  // unfolds it.
                                  IgnorePointer(
                                    ignoring: collapsed.value,
                                    child: OverflowBox(
                                      minWidth: fullWidth,
                                      maxWidth: fullWidth,
                                      minHeight: 0,
                                      maxHeight: double.infinity,
                                      child: Opacity(
                                        opacity: railFade,
                                        child: Transform.scale(
                                          scale: lerpDouble(1, 0.9, t)!,
                                          child: measuredRail,
                                        ),
                                      ),
                                    ),
                                  ),
                                  IgnorePointer(
                                    ignoring: !collapsed.value,
                                    child: Semantics(
                                      button: true,
                                      label: label,
                                      excludeSemantics: true,
                                      child: Tooltip(
                                        message: label,
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: onRestore,
                                          child: Opacity(
                                            opacity: iconFade,
                                            child: Center(
                                              child: Transform.scale(
                                                scale: lerpDouble(
                                                  0.6,
                                                  1,
                                                  iconFade,
                                                )!,
                                                child: Icon(
                                                  collapsedIcon,
                                                  color: c.primary,
                                                  size: DsSizes.iconSm + 2,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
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
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The buyer's tabs: the contents of the floating glass rail.
///
/// Rebuilt to read from the theme rather than a fixed white — it used to stay
/// milk-white in dark mode, floating over aubergine like a leftover from
/// another app. The selected tab now lights a rose gradient tile behind its
/// icon with a soft glow, and the cart carries a live count. The glass itself
/// is drawn by [_MorphingBar], which is what lets it fold into a circle.
class _CustomerNavigationBar extends ConsumerWidget {
  const _CustomerNavigationBar({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<RoleNavigationItem> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The badge belongs to whichever tab *is* the cart, and since Rooms took
    // that slot no buyer tab is. Watching regardless would rebuild the whole
    // bar on every basket change to render nothing.
    final showsCart = destinations.any(
      (item) => item.surface == ExperienceSurface.cart,
    );
    final cartCount = showsCart ? ref.watch(cartCountProvider) : 0;

    return Container(
      // A floor, not a height. The rail used to be pinned at 68 while the
      // label inside it grew with the system text setting, so at anything
      // past ~130% the caption was clipped and then the whole column
      // overflowed. Letting the bar grow costs a few pixels of page and keeps
      // every tab readable.
      constraints: const BoxConstraints(minHeight: _MorphingBar.railFloor),
      padding: const EdgeInsets.symmetric(
        horizontal: DsSpacing.xs,
        vertical: DsSpacing.xs,
      ),
      child: Row(
        children: [
          for (final entry in destinations.asMap().entries) ...[
            // Publishing sits in the middle of the bar, between the halves of
            // the tabs. It used to be an icon in the home header — the one
            // action that makes this a social app, reachable from one screen
            // and noticed on none.
            if (entry.key == destinations.length ~/ 2) const _CreateButton(),
            Expanded(
              child: _CustomerNavItem(
                item: entry.value,
                selected: entry.key == selectedIndex,
                badgeCount: entry.value.surface == ExperienceSurface.cart
                    ? cartCount
                    : 0,
                onTap: () => onSelected(entry.key),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CustomerNavItem extends StatelessWidget {
  const _CustomerNavItem({
    required this.item,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final RoleNavigationItem item;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;

    final label = item.labelOf(context.l10n);

    // One node for the whole tab, announced as a selected/unselected tab
    // rather than as an icon and a caption read out separately. `container`
    // is what collapses the two children into it. The badge is drawn at a
    // fixed size so it cannot swallow the icon at 160% text, so its number is
    // carried here instead — otherwise a screen reader would never hear it.
    return Semantics(
      container: true,
      selected: selected,
      button: true,
      label: badgeCount > 0 ? '$label ($badgeCount)' : label,
      child: ExcludeSemantics(
        child: Tooltip(
          message: label,
          child: InkResponse(
            radius: 34,
            onTap: onTap,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AnimatedContainer(
                      duration: DsMotion.normal,
                      curve: DsMotion.silk,
                      width: 44,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: selected ? context.primaryGradient : null,
                        borderRadius: DsRadius.borderPill,
                        boxShadow: selected
                            ? context.glowShadow(
                                c.primary,
                                blur: 14,
                                alpha: 0.34,
                              )
                            : null,
                      ),
                      child: Icon(
                        selected ? item.selectedIcon : item.icon,
                        color: selected ? c.onPrimary : c.onSurfaceVariant,
                        size: 21,
                      ),
                    ),
                    if (badgeCount > 0)
                      PositionedDirectional(
                        top: -3,
                        end: -1,
                        child: _CountDot(count: badgeCount),
                      ),
                  ],
                ),
                DsGaps.vXxs,
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: context.dsText.caption
                        .tint(selected ? c.primary : c.onSurfaceVariant)
                        .copyWith(
                          fontWeight: selected
                              ? DsTypography.bold
                              : DsTypography.medium,
                        ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The rose disc in the middle of the buyer's bar: post, reel or story.
///
/// Not a tab — it opens the create sheet over whatever she is looking at and
/// never changes which tab is selected, so it carries no selected state.
class _CreateButton extends StatelessWidget {
  const _CreateButton();

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final label = context.l10n.createTooltip;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: DsSpacing.xxs),
      child: Semantics(
        button: true,
        label: label,
        child: ExcludeSemantics(
          child: Tooltip(
            message: label,
            child: InkResponse(
              radius: 30,
              onTap: () => showCreateSheet(context),
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  gradient: context.primaryGradient,
                  shape: BoxShape.circle,
                  boxShadow: context.glowShadow(
                    c.primary,
                    blur: 16,
                    alpha: 0.4,
                  ),
                ),
                child: Icon(Icons.add_rounded, color: c.onPrimary, size: 28),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Live cart tally on the bag tab.
class _CountDot extends StatelessWidget {
  const _CountDot({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    // The tally is furniture, not prose: it stays a 17dp dot at every system
    // text size rather than swelling over the icon it is pinned to. The count
    // still reaches a screen reader — the tab's own semantic label carries it.
    return MediaQuery.withNoTextScaling(
      child: Container(
        constraints: const BoxConstraints(minWidth: 17, minHeight: 17),
        padding: const EdgeInsets.symmetric(horizontal: DsSpacing.xxs),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: c.primary,
          borderRadius: DsRadius.borderPill,
          border: Border.all(color: c.surfaceElevated, width: 1.5),
        ),
        child: Text(
          count > 99 ? '99+' : '$count',
          style: context.dsText.micro.bold
              .tint(c.onPrimary)
              .copyWith(height: 1),
        ),
      ),
    );
  }
}

class _SellerProductShell extends StatelessWidget {
  const _SellerProductShell({
    required this.navigationShell,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    this.quickAction,
    this.onQuickAction,
    this.brandIcon,
    this.brandSubtitle,
  });

  final StatefulNavigationShell navigationShell;
  final List<RoleNavigationItem> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final RoleAction? quickAction;
  final VoidCallback? onQuickAction;

  /// The business's own mark and name in the side rail; the boutique's when
  /// null.
  final IconData? brandIcon;
  final String? brandSubtitle;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 920;
    final palette = context.atelier;
    return Scaffold(
      backgroundColor: palette.background,
      floatingActionButton: wide && quickAction != null
          ? FloatingActionButton.extended(
              tooltip: quickAction!.labelOf(context.l10n),
              backgroundColor: palette.primary,
              foregroundColor: DsColors.onMedia,
              icon: Icon(quickAction!.icon),
              label: Text(quickAction!.labelOf(context.l10n)),
              onPressed: onQuickAction,
            )
          : null,
      body: Stack(
        children: [
          const SellerAtelierBackground(),
          if (wide)
            Row(
              children: [
                _SellerSideNavigation(
                  brandIcon: brandIcon,
                  brandSubtitle: brandSubtitle,
                  destinations: destinations,
                  selectedIndex: selectedIndex,
                  onSelected: onSelected,
                ),
                Expanded(child: navigationShell),
              ],
            )
          else
            // The seller's bar is opaque and does not extend the body under
            // itself, so the page already clears it — but the system inset is
            // spent inside the bar, and a page still adding its own put a
            // gesture bar's worth of blank under every screen.
            MediaQuery.removePadding(
              context: context,
              removeBottom: true,
              child: navigationShell,
            ),
        ],
      ),
      bottomNavigationBar: wide
          ? null
          : _SellerMobileNavigation(
              destinations: destinations,
              selectedIndex: selectedIndex,
              onSelected: onSelected,
            ),
    );
  }
}

class _SellerSideNavigation extends StatelessWidget {
  const _SellerSideNavigation({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    this.brandIcon,
    this.brandSubtitle,
  });

  final IconData? brandIcon;
  final String? brandSubtitle;

  final List<RoleNavigationItem> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final palette = context.atelier;
    return Container(
      width: 268,
      decoration: BoxDecoration(
        color: palette.raised,
        border: Border(right: BorderSide(color: palette.line)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(DsSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SellerBrand(icon: brandIcon, subtitle: brandSubtitle),
              DsGaps.vXl,
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: DsSpacing.sm,
                  vertical: DsSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: palette.background,
                  borderRadius: DsRadius.borderMd,
                  border: Border.all(color: palette.line),
                ),
                child: Row(
                  children: [
                    Icon(Icons.search_rounded, size: 18, color: palette.muted),
                    DsGaps.hXs,
                    Expanded(
                      child: Text(
                        context.l10n.search,
                        overflow: TextOverflow.ellipsis,
                        style: context.dsText.labelMedium.tint(palette.muted),
                      ),
                    ),
                  ],
                ),
              ),
              DsGaps.vLg,
              Expanded(
                child: ListView.separated(
                  itemCount: destinations.length,
                  separatorBuilder: (_, _) => DsGaps.vXxs,
                  itemBuilder: (context, index) => _SellerNavTile(
                    item: destinations[index],
                    selected: index == selectedIndex,
                    onTap: () => onSelected(index),
                  ),
                ),
              ),
              SellerStatusPill(
                label: context.l10n.sellerLiveStore,
                icon: Icons.check_circle_rounded,
                color: palette.positive,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SellerBrand extends StatelessWidget {
  const _SellerBrand({this.icon, this.subtitle});

  final IconData? icon;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final palette = context.atelier;
    final l10n = context.l10n;
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            gradient: palette.headerGradient,
            borderRadius: DsRadius.borderMd,
          ),
          child: Icon(icon ?? Icons.storefront_rounded, color: DsColors.onMedia),
        ),
        DsGaps.hSm,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OharaWordmark(
                semanticLabel: l10n.appTitle,
                size: OharaWordmarkSize.footer,
                color: palette.ink,
              ),
              DsGaps.vXxxs,
              Text(
                subtitle ?? l10n.sellerCommandCentre,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.dsText.caption.tint(palette.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SellerNavTile extends StatelessWidget {
  const _SellerNavTile({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final RoleNavigationItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.atelier;
    final label = item.labelOf(context.l10n);
    return Tooltip(
      message: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: DsRadius.borderMd,
          onTap: onTap,
          child: AnimatedContainer(
            duration: DsMotion.fast,
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: DsSpacing.sm),
            decoration: BoxDecoration(
              color: selected ? palette.primarySoft : Colors.transparent,
              borderRadius: DsRadius.borderMd,
              border: Border.all(
                color: selected
                    ? palette.primary.withValues(alpha: 0.24)
                    : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  selected ? item.selectedIcon : item.icon,
                  size: 20,
                  color: selected ? palette.primary : palette.muted,
                ),
                DsGaps.hSm,
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.dsText.body
                        .tint(selected ? palette.primary : palette.ink)
                        .copyWith(
                          fontWeight: selected
                              ? DsTypography.bold
                              : DsTypography.medium,
                        ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SellerMobileNavigation extends StatelessWidget {
  const _SellerMobileNavigation({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<RoleNavigationItem> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final palette = context.atelier;
    return Container(
      height: 78 + MediaQuery.paddingOf(context).bottom,
      padding: EdgeInsets.fromLTRB(
        10,
        8,
        10,
        8 + MediaQuery.paddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: palette.raised,
        border: Border(top: BorderSide(color: palette.line)),
        boxShadow: palette.shadow,
      ),
      // Every destination on screen at once, each an equal share of the
      // width, icon over label. The old strip scrolled sideways in fixed
      // 92-pixel tiles with the label beside the icon: on a phone the labels
      // were cut to «لو…» / «المن…» and the fifth tab lived off screen.
      child: Row(
        children: [
          for (var index = 0; index < destinations.length; index++)
            Expanded(
              child: _SellerMobileNavItem(
                item: destinations[index],
                selected: index == selectedIndex,
                onTap: () => onSelected(index),
              ),
            ),
        ],
      ),
    );
  }
}

class _SellerMobileNavItem extends StatelessWidget {
  const _SellerMobileNavItem({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final RoleNavigationItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.atelier;
    final label = item.labelOf(context.l10n);
    return Semantics(
      container: true,
      selected: selected,
      button: true,
      label: label,
      child: ExcludeSemantics(
        child: InkResponse(
          radius: 32,
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: DsMotion.fast,
                width: 44,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? palette.primarySoft : Colors.transparent,
                  borderRadius: DsRadius.borderPill,
                ),
                child: Icon(
                  selected ? item.selectedIcon : item.icon,
                  size: 20,
                  color: selected ? palette.primary : palette.muted,
                ),
              ),
              DsGaps.vXxs,
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: context.dsText.caption
                      .tint(selected ? palette.primary : palette.muted)
                      .copyWith(
                        fontWeight: selected
                            ? DsTypography.bold
                            : DsTypography.medium,
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AdminFallbackShell extends StatelessWidget {
  const _AdminFallbackShell({
    required this.navigationShell,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
  });

  final StatefulNavigationShell navigationShell;
  final List<RoleNavigationItem> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.console.background,
      body: Stack(
        children: [
          const AdminChromeBackground(),
          Row(
            children: [
              Container(
                // The console is a landscape-tablet surface, but staff open it
                // on whatever is in their pocket. 88dp of a 360dp phone is a
                // quarter of the width, so the rail narrows on a small screen
                // rather than squeezing the page it exists to navigate.
                width: MediaQuery.sizeOf(context).width < DsBreakpoints.medium
                    ? 64
                    : 88,
                color: context.console.nav,
                child: SafeArea(
                  right: false,
                  child: Column(
                    children: [
                      DsGaps.vMd,
                      const Icon(
                        Icons.admin_panel_settings_rounded,
                        color: DsColors.onMedia,
                      ),
                      DsGaps.vLg,
                      // Scrollable. The console gained sections faster than
                      // the rail gained room: eight destinations on a short
                      // handset ran the fixed column straight off the bottom
                      // of the screen, and the last two could not be reached
                      // at all.
                      Expanded(
                        child: ListView(
                          padding: EdgeInsets.zero,
                          children: [
                            for (final entry in destinations.asMap().entries)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: DsSpacing.xxs,
                                ),
                                child: IconButton(
                                  tooltip: entry.value.labelOf(context.l10n),
                                  isSelected: entry.key == selectedIndex,
                                  onPressed: () => onSelected(entry.key),
                                  icon: Icon(
                                    entry.key == selectedIndex
                                        ? entry.value.selectedIcon
                                        : entry.value.icon,
                                    color: entry.key == selectedIndex
                                        ? DsColors.onMedia
                                        : context.console.navMuted,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(child: navigationShell),
            ],
          ),
        ],
      ),
    );
  }
}
