// The heart on a post, pinned where it broke on real phones:
//
//   1. holding the heart on a 360 pt screen — most Android phones — opened
//      the reaction bar wider than the screen, and its placement threw
//      («تعذّر عرض هذا الجزء»);
//   2. the reaction she left sat at the top of its round button rather than
//      in the middle.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

class _Host extends StatefulWidget {
  const _Host();

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> with SingleTickerProviderStateMixin {
  late final _burst = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  String? _reaction;

  @override
  void dispose() {
    _burst.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ListView(
      children: [
        DsImmersivePost(
          authorName: 'لجين',
          subtitle: 'الآن',
          media: const [],
          caption: 'فستان جديد',
          liked: false,
          saved: false,
          likes: 3,
          comments: 0,
          shares: 0,
          burst: _burst,
          onLike: () {},
          onDoubleTap: () {},
          onComment: () {},
          onShare: () {},
          onSave: () {},
          reaction: _reaction,
          onReact: (value) => setState(() => _reaction = value),
        ),
      ],
    ),
  );
}

Future<void> _pump(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width * 3, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      locale: const Locale('ar'),
      supportedLocales: L10nSetup.supportedLocales,
      localizationsDelegates: const [
        gen.AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const _Host(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final width in [320.0, 360.0, 411.0]) {
    testWidgets('holding the heart opens the bar on a $width pt phone', (
      tester,
    ) async {
      await _pump(tester, width);
      await tester.longPress(find.byIcon(Icons.favorite_border_rounded));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('😍'), findsOneWidget);
    });
  }

  testWidgets('the reaction she left sits in the middle of its button', (
    tester,
  ) async {
    await _pump(tester, 360);
    await tester.longPress(find.byIcon(Icons.favorite_border_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('😍'));
    await tester.pumpAndSettle();

    final glyph = find.byType(DsReactionGlyph).first;
    final disc = find
        .ancestor(of: glyph, matching: find.byType(AnimatedContainer))
        .first;
    expect(tester.getCenter(glyph), tester.getCenter(disc));
  });
}
