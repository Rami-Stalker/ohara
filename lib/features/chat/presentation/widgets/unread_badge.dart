import 'package:flutter/material.dart';

import 'package:ohara/core/design_system/design_system.dart';

/// How many messages are waiting, pressed into a wax seal — or, for a
/// conversation she marked unread herself with nothing new in it, a plain
/// rose dot: there is no number to show, only "come back to this".
class UnreadBadge extends StatelessWidget {
  const UnreadBadge({super.key, required this.count, this.marked = false});

  final int count;

  /// «تعليم كغير مقروءة».
  final bool marked;

  @override
  Widget build(BuildContext context) {
    if (count > 0) return WaxSeal(count: count);
    if (!marked) return const SizedBox.shrink();
    return Container(
      width: DsSpacing.md,
      height: DsSpacing.md,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: context.primaryGradient,
      ),
    );
  }
}
