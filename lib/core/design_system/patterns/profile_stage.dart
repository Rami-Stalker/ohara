import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/media/media_decode.dart';
import 'package:ohara/core/media/media_lightbox.dart';
import 'package:ohara/core/media/media_variants.dart';

/// The profile register: **a portrait in a soft frame**.
///
/// A page on Ohara is a woman, or a boutique, framed the way the sign-in
/// journey frames the brand — in Ohara's soft frame,
/// standing in slow light. The pieces here are the vocabulary every profile is
/// built from:
///
/// * [ProfileHero] — the living ground, the floating chrome and the portrait.
/// * [ProfilePortrait] — the photograph cut to the soft frame, with a turning thread
///   that quickens and brightens while there is a story to watch.
/// * [ProfileNameplate] — name in the display serif, handle and role seal.
/// * [ProfileQuote] — a bio set as something she said.
/// * [ProfileStatTiles] — counts in a row of decorative cards.
/// * [ProfileAwning] — a boutique's figures under a scalloped shop awning.
/// * [ProfileTabBar] — icons that open into a lit pill when chosen.
///
/// Two tones: [ProfileTone.shopper] is rose; [ProfileTone.boutique] is
/// champagne gold, so a shop reads as a shop before a word is read.
enum ProfileTone { shopper, boutique }

// ---------------------------------------------------------------------------
// Hero
// ---------------------------------------------------------------------------

/// The top of a profile: aurora ground, a row of floating glass buttons, and
/// the framed portrait settled at the foot where the ground fades into the page.
class ProfileHero extends StatelessWidget {
  const ProfileHero({
    super.key,
    required this.name,
    this.imageUrl,
    this.tone = ProfileTone.shopper,
    this.hasStory = false,
    this.onPortraitTap,
    this.leading,
    this.actions = const [],
    this.coverUrl,
  });

  final String name;
  final String? imageUrl;

  /// A boutique's cover photograph, drawn in place of the aurora when set.
  final String? coverUrl;
  final ProfileTone tone;
  final bool hasStory;
  final VoidCallback? onPortraitTap;

  /// Usually a back button; null on a root tab.
  final Widget? leading;
  final List<Widget> actions;

  static const double _groundHeight = 296;

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;
    final top = MediaQuery.paddingOf(context).top;

    return SizedBox(
      height: top + _groundHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AuthAurora(
            tone: tone == ProfileTone.boutique
                ? AuroraTone.champagne
                : AuroraTone.rose,
          ),
          if (coverUrl != null && coverUrl!.trim().isNotEmpty)
            CachedNetworkImage(
              imageUrl: MediaVariants.at(coverUrl!, MediaVariants.medium),
              memCacheWidth: MediaDecode.widthFor(
                context,
                MediaQuery.sizeOf(context).width,
              ),
              fit: BoxFit.cover,
              // A cover that fails leaves the aurora showing underneath.
              errorWidget: (_, _, _) => const SizedBox.shrink(),
            ),
          // The ground melts into the page, so the portrait stands on it
          // rather than on a seam.
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              height: 120,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    colors.background.withValues(alpha: 0),
                    colors.background,
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: top + DsSpacing.xs,
            left: DsSpacing.md,
            right: DsSpacing.md,
            child: Row(
              children: [
                ?leading,
                const Spacer(),
                for (var i = 0; i < actions.length; i++) ...[
                  if (i > 0) DsGaps.hXs,
                  actions[i],
                ],
              ],
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: ProfilePortrait(
              name: name,
              imageUrl: imageUrl,
              tone: tone,
              hasStory: hasStory,
              onTap: onPortraitTap,
            ),
          ),
        ],
      ),
    );
  }
}

/// A frosted round button that floats on the hero ground.
class ProfileCircleButton extends StatelessWidget {
  const ProfileCircleButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colors.surface.withValues(alpha: 0.72),
        border: Border.all(color: colors.border.withValues(alpha: 0.7)),
        boxShadow: context.shadowXs,
      ),
      child: IconButton(
        icon: Icon(icon, size: DsSizes.iconSm, color: colors.onSurface),
        tooltip: tooltip,
        onPressed: onPressed,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Portrait
// ---------------------------------------------------------------------------

/// Her photograph cut to the soft frame.
///
/// Framed by a thread that turns slowly: rose for a shopper, champagne for a
/// boutique. While there is a story to watch the thread thickens, turns three
/// times as fast and two sparkles orbit — the frame's version of the story ring,
/// and like the ring it is the thing to tap. With "reduce motion" on it holds
/// still and the thickness alone carries the meaning.
class ProfilePortrait extends StatefulWidget {
  const ProfilePortrait({
    super.key,
    required this.name,
    this.imageUrl,
    this.tone = ProfileTone.shopper,
    this.hasStory = false,
    this.onTap,
    this.width = 128,
  });

  final String name;
  final String? imageUrl;
  final ProfileTone tone;
  final bool hasStory;
  final VoidCallback? onTap;

  /// The frame's width; its height is proportional.
  final double width;

  @override
  State<ProfilePortrait> createState() => _ProfilePortraitState();
}

class _ProfilePortraitState extends State<ProfilePortrait>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still) {
      _controller
        ..stop()
        ..value = 0.15;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final boutique = widget.tone == ProfileTone.boutique;
    final archWidth = widget.width;
    final archHeight = archWidth * 1.16;
    final canvas = Size(archWidth * 1.6, archHeight + 36);
    final arch = Rect.fromLTWH(
      (canvas.width - archWidth) / 2,
      canvas.height - archHeight - 6,
      archWidth,
      archHeight,
    );
    // A story has to be *seen* on the portrait. The thread used to be the
    // same animated gradient either way, 1.5 px thicker with a story — nobody
    // could tell. Now: a plain hairline without, a thick living ring and a
    // «قصة» tag with, as every social app has taught her to read it.
    final thread = widget.hasStory ? 5.5 : 2.0;
    final photo = arch.deflate(thread + 2);

    final portrait = SizedBox.fromSize(
      size: canvas,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _PortraitBackPainter(
                animation: _controller,
                arch: arch,
                thread: thread,
                speed: widget.hasStory ? 3 : 0,
                colors: widget.hasStory
                    ? (boutique ? _boutiqueThread : _shopperThread)
                    : [colors.border, colors.border],
                glow: widget.hasStory
                    ? (boutique ? DsColors.gold400 : colors.primary).withValues(
                        alpha: isDark ? 0.5 : 0.42,
                      )
                    : DsColors.transparent,
                gap: colors.background,
              ),
            ),
          ),
          Positioned.fromRect(
            rect: photo,
            child: ClipPath(
              clipper: DsFrameClipper(radius: photo.width * _portraitRatio),
              child: _PortraitImage(
                name: widget.name,
                imageUrl: widget.imageUrl,
                width: photo.width,
                boutique: boutique,
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _PortraitFrontPainter(
                  animation: _controller,
                  arch: arch,
                  photo: photo,
                  orbit: widget.hasStory,
                  sparkle: isDark ? DsColors.gold300 : DsColors.gold400,
                ),
              ),
            ),
          ),
          if (widget.hasStory)
            Positioned(
              left: 0,
              right: 0,
              top: arch.bottom - DsSpacing.md,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: DsSpacing.sm,
                    vertical: DsSpacing.xxxs,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: boutique ? _boutiqueThread : _shopperThread,
                    ),
                    borderRadius: DsRadius.borderFull,
                    border: Border.all(color: colors.background, width: 2),
                  ),
                  child: Text(
                    context.l10n.profileStoryBadge,
                    style: context.dsText.captionStrong.tint(DsColors.white),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    // Her photograph opens full size: on tap when there is no story to
    // watch, and on a long press always. It used to open nothing at all.
    final photoUrl = widget.imageUrl?.trim() ?? '';
    final VoidCallback? viewPhoto = photoUrl.isEmpty
        ? null
        : () => MediaLightbox.open(context, url: photoUrl, title: widget.name);
    final onTap = widget.onTap ?? viewPhoto;

    return Semantics(
      label: widget.name,
      image: photoUrl.isNotEmpty,
      button: onTap != null,
      excludeSemantics: true,
      child: onTap == null
          ? portrait
          : GestureDetector(
              onTap: onTap,
              onLongPress: viewPhoto,
              behavior: HitTestBehavior.opaque,
              child: portrait,
            ),
    );
  }

  static const _shopperThread = [
    DsColors.primary500,
    DsColors.secondary400,
    DsColors.gold300,
    DsColors.primary300,
    DsColors.primary500,
  ];

  static const _boutiqueThread = [
    DsColors.gold500,
    DsColors.gold200,
    DsColors.primary400,
    DsColors.gold300,
    DsColors.gold500,
  ];
}

class _PortraitImage extends StatelessWidget {
  const _PortraitImage({
    required this.name,
    required this.imageUrl,
    required this.width,
    required this.boutique,
  });

  final String name;
  final String? imageUrl;
  final double width;
  final bool boutique;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl;
    if (url != null && url.isNotEmpty) {
      final pixels = MediaDecode.widthFor(context, width);
      return CachedNetworkImage(
        imageUrl: MediaVariants.at(url, pixels ?? 512),
        fit: BoxFit.cover,
        memCacheWidth: pixels,
        placeholder: (_, _) => ColoredBox(color: context.dsColors.shimmerBase),
        errorWidget: (_, _, _) => _initials(context),
      );
    }
    return _initials(context);
  }

  /// No photograph: her initials, large and in the display serif, on the
  /// tone's own blend.
  Widget _initials(BuildContext context) {
    final words = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    // One letter for an Arabic name: two Arabic initials side by side join
    // into a word — «لمى الحسن» would read «لا».
    final arabic =
        words.isNotEmpty &&
        RegExp(r'[؀-ۿ]').hasMatch(words.first.characters.first);
    final letters = words
        .take(arabic ? 1 : 2)
        .map((part) => part.characters.first)
        .join();
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: boutique
              ? const [DsColors.gold200, DsColors.gold400, DsColors.gold600]
              : const [
                  DsColors.primary300,
                  DsColors.primary600,
                  DsColors.secondary600,
                ],
        ),
      ),
      child: Align(
        alignment: const Alignment(0, 0.05),
        child: letters.isEmpty
            ? Icon(
                Icons.person_rounded,
                size: width * 0.4,
                color: DsColors.onMedia,
              )
            : Text(
                letters,
                style: TextStyle(
                  fontFamily: DsTypography.fontFamilyDisplay,
                  fontFamilyFallback: DsTypography.displayFallback,
                  fontSize: width * 0.34,
                  fontWeight: DsTypography.bold,
                  color: DsColors.onMedia,
                  height: 1,
                ),
              ),
      ),
    );
  }
}

class _PortraitBackPainter extends CustomPainter {
  _PortraitBackPainter({
    required this.animation,
    required this.arch,
    required this.thread,
    required this.speed,
    required this.colors,
    required this.glow,
    required this.gap,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final Rect arch;
  final double thread;
  final int speed;
  final List<Color> colors;
  final Color glow;

  /// The page colour, painted between the thread and the photograph so the
  /// two read as separate lines.
  final Color gap;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;

    canvas.drawPath(
      _portraitPath(arch.inflate(6)),
      Paint()
        ..color = glow
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 28),
    );
    canvas.drawPath(
      _portraitPath(arch),
      Paint()
        ..shader = SweepGradient(
          colors: colors,
          transform: GradientRotation(math.pi * 2 * t * speed),
        ).createShader(arch),
    );
    canvas.drawPath(_portraitPath(arch.deflate(thread)), Paint()..color = gap);
  }

  @override
  bool shouldRepaint(_PortraitBackPainter old) =>
      old.arch != arch ||
      old.thread != thread ||
      old.speed != speed ||
      old.glow != glow ||
      old.gap != gap ||
      old.colors != colors;
}

class _PortraitFrontPainter extends CustomPainter {
  _PortraitFrontPainter({
    required this.animation,
    required this.arch,
    required this.photo,
    required this.orbit,
    required this.sparkle,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final Rect arch;
  final Rect photo;
  final bool orbit;
  final Color sparkle;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    const tau = math.pi * 2;

    // Light through the glass: a pearl sheen down from the top.
    canvas.save();
    canvas.clipPath(_portraitPath(photo));
    canvas.drawRect(
      photo,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.center,
          colors: [Color(0x40FFFFFF), Color(0x00FFFFFF)],
        ).createShader(photo),
    );
    canvas.restore();

    // A fine pearl line just inside the photograph.
    canvas.drawPath(
      _portraitPath(photo.deflate(6)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x59FFFFFF),
    );

    // The sparkle at the top.
    final pulse = (math.sin(tau * t * 4) + 1) / 2;
    _star(
      canvas,
      Offset(arch.center.dx, arch.top - 12),
      13 + 4 * pulse,
      sparkle.withValues(alpha: 0.55 + 0.45 * pulse),
    );

    if (!orbit) return;
    final rx = arch.width * 0.72;
    final ry = arch.height * 0.5;
    for (var i = 0; i < 2; i++) {
      final angle = tau * t * 2 + i * math.pi;
      final depth = (math.sin(angle) + 1) / 2;
      _star(
        canvas,
        Offset(
          arch.center.dx + rx * math.cos(angle),
          arch.center.dy + ry * math.sin(angle) * 0.85,
        ),
        7 + 5 * depth,
        sparkle.withValues(alpha: 0.3 + 0.6 * depth),
      );
    }
  }

  @override
  bool shouldRepaint(_PortraitFrontPainter old) =>
      old.arch != arch ||
      old.photo != photo ||
      old.orbit != orbit ||
      old.sparkle != sparkle;
}

/// The portrait's corners: rounder than a tile's, because it holds a face.
const double _portraitRatio = 0.28;

/// The portrait's frame in [r], its corners kept in proportion to its width.
Path _portraitPath(Rect r) =>
    dsFramePath(r, radius: r.width * _portraitRatio);

/// The couture bow.
void _star(Canvas canvas, Offset centre, double size, Color colour) =>
    paintDsBow(canvas, centre, size, colour);

// ---------------------------------------------------------------------------
// Nameplate
// ---------------------------------------------------------------------------

/// Name in the display serif, the handle, a role seal and where she is.
class ProfileNameplate extends StatelessWidget {
  const ProfileNameplate({
    super.key,
    required this.name,
    required this.roleLabel,
    this.username,
    this.tone = ProfileTone.shopper,
    this.isVerified = false,
    this.verifiedLabel,
    this.location,
  });

  final String name;
  final String? username;
  final String roleLabel;
  final ProfileTone tone;
  final bool isVerified;

  /// Read aloud for the verified mark.
  final String? verifiedLabel;
  final String? location;

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;
    final text = context.dsText;
    final boutique = tone == ProfileTone.boutique;
    final ink = boutique
        ? [DsColors.gold600, colors.primary, DsColors.gold500]
        : [colors.primary, colors.secondary, colors.primary];

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: ShaderMask(
                blendMode: BlendMode.srcIn,
                shaderCallback: (bounds) =>
                    LinearGradient(colors: ink).createShader(bounds),
                child: Text(
                  name,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: text.pageTitle.bold.copyWith(
                    color: DsColors.onMedia,
                    height: 1.2,
                  ),
                ),
              ),
            ),
            if (isVerified) ...[
              DsGaps.hXs,
              Icon(
                Icons.verified_rounded,
                size: DsSizes.iconMd,
                color: boutique ? DsColors.gold500 : colors.primary,
                semanticLabel: verifiedLabel,
              ),
            ],
          ],
        ),
        DsGaps.vXs,
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: DsSpacing.xs,
          runSpacing: DsSpacing.xxs,
          children: [
            if (username != null && username!.isNotEmpty)
              Text(
                '@$username',
                textDirection: TextDirection.ltr,
                style: text.body.copyWith(color: colors.onSurfaceVariant),
              ),
            _RoleSeal(label: roleLabel, boutique: boutique),
          ],
        ),
        if (location != null && location!.isNotEmpty) ...[
          DsGaps.vXs,
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.place_rounded,
                size: DsSizes.iconXs,
                color: boutique ? DsColors.gold500 : colors.primary,
              ),
              DsGaps.hXxs,
              Flexible(
                child: Text(
                  location!,
                  style: text.bodySmall.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// The role as a small seal: a gold blend for a boutique, a blush one for a
/// shopper, each with its mark.
class _RoleSeal extends StatelessWidget {
  const _RoleSeal({required this.label, required this.boutique});

  final String label;
  final bool boutique;

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;
    final ink = boutique ? DsColors.onGold : colors.onPrimaryContainer;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: DsSpacing.sm,
        vertical: DsSpacing.xxxs,
      ),
      decoration: BoxDecoration(
        borderRadius: DsRadius.borderPill,
        gradient: boutique
            ? DsGradients.gold
            : LinearGradient(
                colors: [colors.primaryContainer, colors.secondaryContainer],
              ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            boutique ? Icons.storefront_rounded : Icons.spa_rounded,
            size: DsSizes.iconXxs,
            color: ink,
          ),
          DsGaps.hXxs,
          Text(label, style: context.dsText.captionStrong.copyWith(color: ink)),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Quote
// ---------------------------------------------------------------------------

/// A bio set as something she said: centred, between two large quote marks
/// in the display serif.
class ProfileQuote extends StatelessWidget {
  const ProfileQuote({
    super.key,
    required this.text,
    this.tone = ProfileTone.shopper,
  });

  final String text;
  final ProfileTone tone;

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;
    final mark =
        (tone == ProfileTone.boutique ? DsColors.gold400 : colors.primary)
            .withValues(alpha: 0.35);
    final markStyle = TextStyle(
      fontFamily: DsTypography.fontFamilyDisplay,
      fontSize: 56,
      height: 1,
      fontWeight: DsTypography.bold,
      color: mark,
    );

    // Her words on a soft decorative card: rose blossom for a shopper, pearl
    // for a boutique, with the ornament kept to the corner the closing quote
    // mark does not use.
    final style = tone == ProfileTone.boutique
        ? OharaCardStyle.pearl
        : OharaCardStyle.blossom;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: DsSpacing.lg),
      child: OharaDecorativeCard(
        style: style,
        density: OharaDecorationDensity.subtle,
        padding: EdgeInsets.zero,
        child: Stack(
          children: [
            PositionedDirectional(
              top: -DsSpacing.xxs,
              start: DsSpacing.sm,
              child: ExcludeSemantics(child: Text('“', style: markStyle)),
            ),
            PositionedDirectional(
              bottom: -DsSpacing.xl,
              end: DsSpacing.sm,
              child: ExcludeSemantics(child: Text('”', style: markStyle)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: DsSpacing.xxl,
                vertical: DsSpacing.lg,
              ),
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: context.dsText.body.copyWith(
                  color: OharaCardPalette.of(context, style).ink,
                  height: 1.65,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Stats
// ---------------------------------------------------------------------------

/// One count on a profile.
@immutable
class ProfileStatItem {
  const ProfileStatItem({
    required this.value,
    required this.label,
    this.icon,
    this.onTap,
  });

  final String value;
  final String label;

  /// The mark above the figure, on a round badge.
  final IconData? icon;

  /// What the count opens. A count that cannot be opened reads as decoration.
  final VoidCallback? onTap;
}

/// Counts in a row of [OharaDecorativeCard]s.
///
/// The row varies the way the brand reference does: a shopper's counts are
/// rose blossom, lavender and satin; a boutique's are pearl, rose-gold and
/// blossom. The first card's flowers grow from the start corner and the rest
/// from the end, so the row reads as a set. Inside: the icon on its badge,
/// the figure in the display serif, and the label.
class ProfileStatTiles extends StatelessWidget {
  const ProfileStatTiles({
    super.key,
    required this.items,
    this.tone = ProfileTone.shopper,
  });

  final List<ProfileStatItem> items;
  final ProfileTone tone;

  static const _shopper = [
    OharaCardStyle.blossom,
    OharaCardStyle.lavender,
    OharaCardStyle.satin,
  ];
  static const _boutique = [
    OharaCardStyle.pearl,
    OharaCardStyle.roseGold,
    OharaCardStyle.blossom,
  ];

  @override
  Widget build(BuildContext context) {
    final styles = tone == ProfileTone.boutique ? _boutique : _shopper;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: DsSpacing.lg),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) DsGaps.hSm,
              Expanded(
                child: _StatCard(
                  item: items[i],
                  style: styles[i % styles.length],
                  // The last style is the soft one: its badge is a tint, not
                  // a solid, as in the reference.
                  filled: i % styles.length != styles.length - 1,
                  corner: i == 0 ? OharaCorner.topStart : OharaCorner.topEnd,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.item,
    required this.style,
    required this.filled,
    required this.corner,
  });

  final ProfileStatItem item;
  final OharaCardStyle style;
  final bool filled;
  final OharaCorner corner;

  @override
  Widget build(BuildContext context) {
    final palette = OharaCardPalette.of(context, style);
    final icon = item.icon;
    return OharaDecorativeCard(
      style: style,
      ornamentCorner: corner,
      radius: DsRadius.xxl,
      onTap: item.onTap,
      semanticLabel: '${item.label} ${item.value}',
      padding: const EdgeInsets.fromLTRB(
        DsSpacing.xs,
        DsSpacing.md,
        DsSpacing.xs,
        DsSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[
            OharaIconBadge(icon: icon, style: style, size: 40, filled: filled),
            DsGaps.vXs,
          ],
          FittedBox(
            child: Text(
              item.value,
              style: context.dsText.sectionTitle.displayFamily.bold.copyWith(
                color: palette.accentDeep,
                height: 1.1,
              ),
            ),
          ),
          DsGaps.vXxs,
          Text(
            item.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.dsText.labelMedium.copyWith(color: palette.inkSoft),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Awning
// ---------------------------------------------------------------------------

/// A boutique's figures under a shop awning: champagne and cream stripes with
/// a scalloped edge, over a pearl card.
class ProfileAwning extends StatelessWidget {
  const ProfileAwning({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  static const double _awningHeight = 34;

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: DsSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: _awningHeight,
            child: CustomPaint(
              painter: _AwningPainter(
                stripe: DsColors.gold300,
                cream: isDark ? DsColors.gold700 : DsColors.gold50,
              ),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: DsSpacing.xs),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: DsSpacing.md,
                      vertical: DsSpacing.xxxs,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: DsRadius.borderPill,
                      color: colors.surface,
                      boxShadow: context.shadowXs,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.storefront_rounded,
                          size: DsSizes.iconXxs,
                          color: DsColors.gold600,
                        ),
                        DsGaps.hXxs,
                        Text(
                          title,
                          style: context.dsText.captionStrong.copyWith(
                            color: colors.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(
              DsSpacing.md,
              DsSpacing.lg,
              DsSpacing.md,
              DsSpacing.md,
            ),
            decoration: BoxDecoration(
              color: (isDark ? colors.surfaceElevated : colors.surface)
                  .withValues(alpha: 0.92),
              borderRadius: const BorderRadius.vertical(
                bottom: DsRadius.circularXxl,
              ),
              border: Border.all(
                color: DsColors.gold300.withValues(alpha: 0.5),
              ),
              boxShadow: context.shadowSoft,
            ),
            child: child,
          ),
        ],
      ),
    );
  }
}

class _AwningPainter extends CustomPainter {
  const _AwningPainter({required this.stripe, required this.cream});

  final Color stripe;
  final Color cream;

  @override
  void paint(Canvas canvas, Size size) {
    const stripes = 9;
    final w = size.width / stripes;
    final scallop = w / 2;
    final body = size.height - scallop;

    final outline = Path()
      ..moveTo(0, DsRadius.lg)
      ..quadraticBezierTo(0, 0, DsRadius.lg, 0)
      ..lineTo(size.width - DsRadius.lg, 0)
      ..quadraticBezierTo(size.width, 0, size.width, DsRadius.lg)
      ..lineTo(size.width, body);
    for (var i = stripes - 1; i >= 0; i--) {
      final left = i * w;
      outline.arcToPoint(
        Offset(left, body),
        radius: Radius.circular(scallop),
        clockwise: true,
      );
    }
    outline.close();

    canvas.save();
    canvas.clipPath(outline);
    for (var i = 0; i < stripes; i++) {
      canvas.drawRect(
        Rect.fromLTWH(i * w, 0, w + 0.5, size.height),
        Paint()..color = i.isEven ? stripe : cream,
      );
    }
    // A soft fold of shade under the top edge.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x26FFFFFF), Color(0x00FFFFFF), Color(0x1A6A5232)] // gold700 @ 10%,
        ).createShader(Offset.zero & size),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_AwningPainter old) =>
      old.stripe != stripe || old.cream != cream;
}

// ---------------------------------------------------------------------------
// Tabs
// ---------------------------------------------------------------------------

/// One tab: its mark and its name.
@immutable
class ProfileTabItem {
  const ProfileTabItem({required this.icon, required this.label});

  final IconData icon;
  final String label;
}

/// Tabs as a frosted rail of icons; the chosen one opens into a lit pill that
/// carries its name. Five tabs fit a phone this way where five labelled chips
/// would not, and the name is never far — it is on the one she is reading.
class ProfileTabBar extends StatelessWidget {
  const ProfileTabBar({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelect,
    this.tone = ProfileTone.shopper,
  });

  final List<ProfileTabItem> items;
  final int selected;
  final ValueChanged<int> onSelect;
  final ProfileTone tone;

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;
    final boutique = tone == ProfileTone.boutique;
    final lit = boutique
        ? const LinearGradient(colors: [DsColors.gold400, DsColors.gold600])
        : context.primaryGradient;

    return Center(
      child: Container(
        padding: const EdgeInsets.all(DsSpacing.xxs),
        decoration: BoxDecoration(
          borderRadius: DsRadius.borderPill,
          color: colors.surface.withValues(alpha: 0.85),
          border: Border.all(color: colors.border.withValues(alpha: 0.7)),
          boxShadow: context.shadowSoft,
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < items.length; i++)
                Semantics(
                  selected: i == selected,
                  button: true,
                  label: items[i].label,
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: () => onSelect(i),
                    behavior: HitTestBehavior.opaque,
                    child: AnimatedContainer(
                      duration: DsMotion.moderate,
                      curve: DsMotion.gentle,
                      height: 44,
                      padding: EdgeInsets.symmetric(
                        horizontal: i == selected ? DsSpacing.md : DsSpacing.sm,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: DsRadius.borderPill,
                        gradient: i == selected ? lit : null,
                        boxShadow: i == selected
                            ? context.glowShadow(
                                boutique ? DsColors.gold500 : colors.primary,
                                blur: 14,
                                alpha: 0.3,
                              )
                            : null,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            items[i].icon,
                            size: DsSizes.iconSm,
                            color: i == selected
                                ? DsColors.onMedia
                                : colors.onSurfaceVariant,
                          ),
                          AnimatedSize(
                            duration: DsMotion.moderate,
                            curve: DsMotion.gentle,
                            child: i == selected
                                ? Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                      start: DsSpacing.xs,
                                    ),
                                    child: Text(
                                      items[i].label,
                                      style: context.dsText.labelStrong
                                          .copyWith(color: DsColors.onMedia),
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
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
