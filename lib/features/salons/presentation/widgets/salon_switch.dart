import 'package:flutter/material.dart';
import 'package:ohara/core/design_system/design_system.dart';

/// The one toggle this feature draws, in the app's own colours.
///
/// The theme carries no `switchTheme`, so a bare `Switch` falls back to
/// Material's defaults — which is why the editor's switches did not match the
/// booking screen's. Every switch in «الصالونات» goes through here instead.
class SalonSwitch extends StatelessWidget {
  const SalonSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    return Switch(
      value: value,
      onChanged: onChanged,
      activeThumbColor: c.onPrimary,
      activeTrackColor: c.primary,
      inactiveThumbColor: c.surface,
      inactiveTrackColor: c.surfaceVariant,
      trackOutlineColor: WidgetStatePropertyAll(c.border),
    );
  }
}
