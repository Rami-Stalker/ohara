import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/app_exception.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/utils/relative_time.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/live/data/live_remote_datasource.dart';
import 'package:ohara/features/live/presentation/live_providers.dart';
import 'package:ohara/features/live/presentation/screens/live_feed_screen.dart';
import 'package:ohara/features/live/presentation/video/live_video_session.dart';
import 'package:ohara/features/live/presentation/widgets/live_thumb.dart';

/// How often a viewer's comments and the pinned piece catch up.
const _commentsEvery = Duration(seconds: 3);
const _streamEvery = Duration(seconds: 10);
const _commentsKept = 60;

/// One stream, for the woman watching and for the boutique running it.
///
/// The picture comes from the video provider; everything she can act on —
/// the pinned piece, the live-only code, the comments — comes from Ohara, so
/// it works the same whichever provider carries the video.
class LiveStreamScreen extends ConsumerStatefulWidget {
  const LiveStreamScreen({super.key, required this.streamId});

  final String streamId;

  @override
  ConsumerState<LiveStreamScreen> createState() => _LiveStreamScreenState();
}

class _LiveStreamScreenState extends ConsumerState<LiveStreamScreen> {
  LiveStream? _stream;
  Object? _loadError;
  LiveVideoSession? _video;
  bool _joining = false;
  final List<LiveComment> _comments = [];
  Timer? _commentsTimer;
  Timer? _streamTimer;

  LiveRemoteDataSource get _api => ref.read(liveDataSourceProvider);

  @override
  void initState() {
    super.initState();
    _load();
    _streamTimer = Timer.periodic(_streamEvery, (_) => _load());
    _commentsTimer = Timer.periodic(_commentsEvery, (_) => _pollComments());
  }

  @override
  void dispose() {
    _commentsTimer?.cancel();
    _streamTimer?.cancel();
    _video?.removeListener(_videoChanged);
    _video?.close();
    super.dispose();
  }

  void _videoChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    try {
      final stream = await _api.detail(widget.streamId);
      if (!mounted) return;
      final wasLive = _stream?.isLive ?? false;
      setState(() {
        _stream = stream;
        _loadError = null;
      });
      // A viewer joins on her own; the boutique joins when she presses start.
      if (stream.isLive && !stream.isMine && _video == null) await _watch();
      if (wasLive && stream.isOver) await _leaveVideo();
    } catch (error) {
      if (mounted && _stream == null) setState(() => _loadError = error);
    }
  }

  Future<void> _pollComments() async {
    final stream = _stream;
    if (stream == null || !stream.isLive) return;
    try {
      final fresh = await _api.comments(
        stream.id,
        after: _comments.isEmpty ? null : _comments.last.createdAt,
      );
      if (!mounted || fresh.isEmpty) return;
      final known = _comments.map((comment) => comment.id).toSet();
      setState(() {
        _comments.addAll(fresh.where((comment) => !known.contains(comment.id)));
        if (_comments.length > _commentsKept) {
          _comments.removeRange(0, _comments.length - _commentsKept);
        }
      });
    } catch (_) {
      // The next tick tries again; a missed poll is not worth an error.
    }
  }

  Future<void> _connect(LiveJoin join) async {
    final video = createLiveVideoSession(join.provider);
    if (video == null) return;
    video.addListener(_videoChanged);
    setState(() => _video = video);
    await video.connect(join);
  }

  Future<void> _watch() async {
    final stream = _stream;
    if (stream == null || !stream.videoAvailable || _joining) return;
    _joining = true;
    try {
      await _connect(await _api.watch(stream.id));
    } catch (error) {
      await _leaveVideo();
      if (mounted) _fail(error);
    } finally {
      _joining = false;
    }
  }

  Future<void> _leaveVideo() async {
    final video = _video;
    if (video == null) return;
    video.removeListener(_videoChanged);
    if (mounted) setState(() => _video = null);
    await video.close();
  }

  // ── The boutique ─────────────────────────────────────────────────────────

  Future<void> _start() async {
    final stream = _stream;
    if (stream == null || _joining) return;
    setState(() => _joining = true);
    try {
      final join = await _api.start(stream.id);
      await _load();
      await _connect(join);
    } catch (error) {
      await _leaveVideo();
      if (mounted) _fail(error);
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  Future<void> _end() async {
    final stream = _stream;
    if (stream == null) return;
    final l10n = context.l10n;
    final sure = await DsDialog.confirm(
      context,
      title: l10n.liveEndConfirmTitle,
      message: l10n.liveEndConfirmMessage,
      confirmLabel: l10n.liveEnd,
      destructive: true,
    );
    if (!sure || !mounted) return;
    try {
      final ended = await _api.end(stream.id);
      await _leaveVideo();
      ref.invalidate(myLiveStreamsProvider);
      if (mounted) setState(() => _stream = ended);
    } catch (error) {
      if (mounted) _fail(error);
    }
  }

  Future<void> _pin(LiveProduct product) async {
    final stream = _stream;
    if (stream == null) return;
    try {
      final updated = await _api.pin(stream.id, product.offerId);
      if (mounted) setState(() => _stream = updated);
    } catch (error) {
      if (mounted) _fail(error);
    }
  }

  Future<void> _hide(LiveComment comment) async {
    final stream = _stream;
    if (stream == null || !stream.isMine) return;
    final l10n = context.l10n;
    final sure = await DsDialog.confirm(
      context,
      title: l10n.liveHideCommentTitle,
      message: comment.text,
      confirmLabel: l10n.liveHideComment,
      destructive: true,
    );
    if (!sure || !mounted) return;
    try {
      await _api.hideComment(stream.id, comment.id);
      if (mounted) setState(() => _comments.remove(comment));
    } catch (error) {
      if (mounted) _fail(error);
    }
  }

  // ── The viewer ───────────────────────────────────────────────────────────

  Future<void> _writeComment() async {
    final stream = _stream;
    if (stream == null) return;
    final l10n = context.l10n;
    if (!ref.read(authNotifierProvider).isAuthenticated) {
      DsSnackbar.error(context, l10n.liveSignIn);
      return;
    }
    final text = await DsBottomSheet.showTitled<String>(
      context,
      title: l10n.liveCommentTitle,
      child: const _CommentSheet(),
    );
    if (text == null || !mounted) return;
    try {
      final posted = await _api.comment(stream.id, text);
      if (posted != null && mounted) {
        setState(() {
          if (!_comments.any((comment) => comment.id == posted.id)) {
            _comments.add(posted);
          }
        });
      }
    } catch (error) {
      if (mounted) _fail(error);
    }
  }

  Future<void> _copyCode(LiveOffer offer) async {
    await Clipboard.setData(ClipboardData(text: offer.code));
    if (mounted) DsSnackbar.success(context, context.l10n.liveCodeCopied);
  }

  void _openProduct(LiveProduct product) =>
      context.push(RoutePaths.productDetailsOf(product.productId));

  Future<void> _showProducts() async {
    final stream = _stream;
    if (stream == null) return;
    await DsBottomSheet.showTitled<void>(
      context,
      title: context.l10n.liveProductsTitle(stream.products.length),
      child: _ProductsSheet(
        products: stream.products,
        canPin: stream.isMine && stream.isLive,
        onOpen: (product) {
          Navigator.of(context).pop();
          _openProduct(product);
        },
        onPin: (product) {
          Navigator.of(context).pop();
          _pin(product);
        },
      ),
    );
  }

  void _fail(Object error) => DsSnackbar.error(
    context,
    error is AppException ? error.message : context.l10n.liveActionFailed,
  );

  // ── Layout ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final stream = _stream;
    if (stream == null) {
      return Scaffold(
        backgroundColor: c.background,
        appBar: OharaAppBar(title: l10n.liveTitle),
        body: _loadError == null
            ? const Center(child: DsLoadingIndicator())
            : DsErrorState(message: l10n.liveLoadFailed, onRetry: _load),
      );
    }
    final video = _video;
    final ink = c.onInverseSurface;
    return Scaffold(
      backgroundColor: c.inverseSurface,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (video != null)
            video.buildView(context, placeholder: _Waiting(stream: stream))
          else
            _Waiting(stream: stream),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(DsSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _TopBar(
                    stream: stream,
                    audience: stream.isMine ? video?.audience : null,
                  ),
                  const Spacer(),
                  if (stream.isLive) ...[
                    _Comments(
                      comments: _comments,
                      onLongPress: stream.isMine ? _hide : null,
                    ),
                    DsGaps.vSm,
                  ],
                  if (stream.liveOffer case final offer? when stream.isLive)
                    Padding(
                      padding: const EdgeInsets.only(bottom: DsSpacing.xs),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: ActionChip(
                          avatar: Icon(
                            Icons.local_offer_rounded,
                            color: c.success,
                          ),
                          label: Text(
                            l10n.liveCodeChip(
                              offer.discountPercent,
                              offer.code,
                            ),
                          ),
                          onPressed: () => _copyCode(offer),
                        ),
                      ),
                    ),
                  if (stream.pinned case final pinned?)
                    _PinnedCard(
                      product: pinned,
                      onTap: () => _openProduct(pinned),
                    ),
                  DsGaps.vSm,
                  _BottomBar(
                    stream: stream,
                    video: video,
                    joining: _joining,
                    ink: ink,
                    onStart: _start,
                    onEnd: _end,
                    onComment: _writeComment,
                    onProducts: _showProducts,
                    onRemind: () async {
                      await toggleLiveReminder(context, ref, stream.id);
                      await _load();
                    },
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

/// What fills the screen before (or without) a picture.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.stream});

  final LiveStream stream;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final ink = c.onInverseSurface;
    final when = stream.scheduledAt;
    final String message;
    if (stream.isOver) {
      message = l10n.liveEnded;
    } else if (stream.isLive && !stream.videoAvailable) {
      message = l10n.liveVideoUnavailable;
    } else if (stream.isLive) {
      message = stream.isMine ? l10n.liveHostReady : l10n.liveConnecting;
    } else if (when != null) {
      message = l10n.liveStartsAt(formatScheduleTime(l10n, when));
    } else {
      message = l10n.liveStartsSoon;
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(DsSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LiveThumb(url: stream.cardImage, size: DsSizes.avatarHero),
            DsGaps.vMd,
            Text(
              stream.title,
              textAlign: TextAlign.center,
              style: context.dsText.sectionTitle.tint(ink),
            ),
            DsGaps.vXs,
            Text(
              message,
              textAlign: TextAlign.center,
              style: context.dsText.body.tint(ink),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.stream, this.audience});

  final LiveStream stream;
  final int? audience;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final ink = c.onInverseSurface;
    return Row(
      children: [
        DsAvatar(
          imageUrl: stream.sellerImage,
          name: stream.sellerName,
          size: DsSizes.avatarSm,
          onTap: () => context.push(RoutePaths.userProfileOf(stream.sellerId)),
        ),
        DsGaps.hXs,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                stream.sellerName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.dsText.labelStrong.tint(ink),
              ),
              Row(
                children: [
                  if (stream.isLive) LiveBadge(label: l10n.liveBadge),
                  if (audience != null) ...[
                    DsGaps.hXs,
                    DsBadge(
                      label: l10n.liveAudience(audience!),
                      tone: DsBadgeTone.neutral,
                      icon: Icons.visibility_outlined,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        DsIconButton(
          icon: Icons.close_rounded,
          variant: DsIconButtonVariant.glass,
          tooltip: l10n.close,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ],
    );
  }
}

class _Comments extends StatelessWidget {
  const _Comments({required this.comments, this.onLongPress});

  final List<LiveComment> comments;
  final ValueChanged<LiveComment>? onLongPress;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final ink = c.onInverseSurface;
    final recent = comments.length > 6
        ? comments.sublist(comments.length - 6)
        : comments;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final comment in recent)
          GestureDetector(
            onLongPress: onLongPress == null
                ? null
                : () => onLongPress!(comment),
            child: Padding(
              padding: const EdgeInsets.only(bottom: DsSpacing.xxs),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${comment.userName}  ',
                      style: context.dsText.captionStrong.tint(ink),
                    ),
                    TextSpan(
                      text: comment.text,
                      style: context.dsText.caption.tint(ink),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _PinnedCard extends StatelessWidget {
  const _PinnedCard({required this.product, required this.onTap});

  final LiveProduct product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    return SurfaceCard(
      padding: const EdgeInsets.all(DsSpacing.xs),
      onTap: onTap,
      child: Row(
        children: [
          LiveThumb(url: product.image, size: DsSizes.thumbSm),
          DsGaps.hSm,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.dsText.labelStrong.tint(c.onSurface),
                ),
                Text(
                  product.inStock ? product.price.format() : l10n.liveSoldOut,
                  style: context.dsText.captionStrong.tint(
                    product.inStock ? c.price : c.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (product.inStock)
            PrimaryButton(
              label: l10n.liveShopNow,
              size: DsButtonSize.sm,
              onPressed: onTap,
            ),
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.stream,
    required this.video,
    required this.joining,
    required this.ink,
    required this.onStart,
    required this.onEnd,
    required this.onComment,
    required this.onProducts,
    required this.onRemind,
  });

  final LiveStream stream;
  final LiveVideoSession? video;
  final bool joining;
  final Color ink;
  final VoidCallback onStart;
  final VoidCallback onEnd;
  final VoidCallback onComment;
  final VoidCallback onProducts;
  final VoidCallback onRemind;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final productsButton = DsIconButton(
      icon: Icons.shopping_bag_outlined,
      variant: DsIconButtonVariant.glass,
      tooltip: l10n.liveProductsTitle(stream.products.length),
      onPressed: onProducts,
    );

    if (stream.isOver) {
      return SecondaryButton(
        label: l10n.liveProductsTitle(stream.products.length),
        icon: Icons.shopping_bag_outlined,
        onPressed: onProducts,
      );
    }

    if (stream.isMine) {
      final session = video;
      if (session == null) {
        return Row(
          children: [
            productsButton,
            DsGaps.hSm,
            Expanded(
              child: PrimaryButton(
                label: stream.isLive ? l10n.liveRejoin : l10n.liveGoLive,
                icon: Icons.videocam_rounded,
                isLoading: joining,
                onPressed: stream.videoAvailable ? onStart : null,
              ),
            ),
            if (stream.isLive) ...[
              DsGaps.hSm,
              DsIconButton(
                icon: Icons.stop_circle_outlined,
                variant: DsIconButtonVariant.glass,
                tooltip: l10n.liveEnd,
                onPressed: onEnd,
              ),
            ],
          ],
        );
      }
      return Row(
        children: [
          productsButton,
          DsGaps.hXs,
          DsIconButton(
            icon: session.micOn ? Icons.mic_rounded : Icons.mic_off_rounded,
            variant: DsIconButtonVariant.glass,
            tooltip: session.micOn ? l10n.liveMicOff : l10n.liveMicOn,
            onPressed: () => session.setMic(on: !session.micOn),
          ),
          DsGaps.hXs,
          DsIconButton(
            icon: session.cameraOn
                ? Icons.videocam_rounded
                : Icons.videocam_off_rounded,
            variant: DsIconButtonVariant.glass,
            tooltip: session.cameraOn ? l10n.liveCameraOff : l10n.liveCameraOn,
            onPressed: () => session.setCamera(on: !session.cameraOn),
          ),
          DsGaps.hXs,
          DsIconButton(
            icon: Icons.cameraswitch_rounded,
            variant: DsIconButtonVariant.glass,
            tooltip: l10n.liveFlipCamera,
            onPressed: session.flipCamera,
          ),
          const Spacer(),
          PrimaryButton(
            label: l10n.liveEnd,
            icon: Icons.stop_rounded,
            size: DsButtonSize.sm,
            onPressed: onEnd,
          ),
        ],
      );
    }

    if (!stream.isLive) {
      return Row(
        children: [
          productsButton,
          DsGaps.hSm,
          Expanded(
            child: PrimaryButton(
              label: stream.reminded ? l10n.liveReminded : l10n.liveRemindMe,
              icon: stream.reminded
                  ? Icons.notifications_active_rounded
                  : Icons.notifications_none_rounded,
              onPressed: onRemind,
            ),
          ),
        ],
      );
    }

    return Row(
      children: [
        productsButton,
        DsGaps.hSm,
        Expanded(
          child: SecondaryButton(
            label: l10n.liveCommentHint,
            icon: Icons.chat_bubble_outline_rounded,
            onPressed: onComment,
          ),
        ),
      ],
    );
  }
}

class _ProductsSheet extends StatelessWidget {
  const _ProductsSheet({
    required this.products,
    required this.canPin,
    required this.onOpen,
    required this.onPin,
  });

  final List<LiveProduct> products;
  final bool canPin;
  final ValueChanged<LiveProduct> onOpen;
  final ValueChanged<LiveProduct> onPin;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final product in products)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: LiveThumb(url: product.image, size: DsSizes.thumbSm),
            title: Text(
              product.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.dsText.labelStrong.tint(c.onSurface),
            ),
            subtitle: Text(
              product.inStock ? product.price.format() : l10n.liveSoldOut,
              style: context.dsText.caption.tint(c.onSurfaceVariant),
            ),
            onTap: () => onOpen(product),
            trailing: canPin
                ? DsIconButton(
                    icon: product.pinned
                        ? Icons.push_pin_rounded
                        : Icons.push_pin_outlined,
                    variant: DsIconButtonVariant.ghost,
                    tooltip: l10n.livePin,
                    onPressed: () => onPin(product),
                  )
                : null,
          ),
      ],
    );
  }
}

class _CommentSheet extends StatefulWidget {
  const _CommentSheet();

  @override
  State<_CommentSheet> createState() => _CommentSheetState();
}

class _CommentSheetState extends State<_CommentSheet> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send() {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        DsInputField(
          controller: _text,
          hint: l10n.liveCommentHint,
          maxLength: 200,
          autofocus: true,
          onSubmitted: (_) => _send(),
        ),
        DsGaps.vXs,
        Text(
          l10n.qaNoContacts,
          style: context.dsText.caption.tint(context.dsColors.onSurfaceVariant),
        ),
        DsGaps.vMd,
        PrimaryButton(
          label: l10n.qaSend,
          icon: Icons.send_rounded,
          onPressed: _send,
        ),
      ],
    );
  }
}
