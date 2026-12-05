import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/media/media_decode.dart';

/// A square product or cover picture, decoded at the size it is drawn.
class LiveThumb extends StatelessWidget {
  const LiveThumb({super.key, required this.url, required this.size});

  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final source = url;
    return ClipRRect(
      borderRadius: BorderRadius.circular(DsRadius.sm),
      child: SizedBox.square(
        dimension: size,
        child: source == null || source.isEmpty
            ? ColoredBox(
                color: c.surfaceVariant,
                child: Icon(Icons.checkroom_rounded, color: c.onSurfaceVariant),
              )
            : CachedNetworkImage(
                imageUrl: source,
                memCacheWidth: MediaDecode.widthFor(context, size),
                fit: BoxFit.cover,
                errorWidget: (_, _, _) => ColoredBox(color: c.surfaceVariant),
              ),
      ),
    );
  }
}

/// The red «مباشر» pill.
class LiveBadge extends StatelessWidget {
  const LiveBadge({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) =>
      DsBadge(label: label, tone: DsBadgeTone.sale, icon: Icons.circle);
}
