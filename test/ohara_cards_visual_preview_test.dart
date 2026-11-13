// Renders OHARA's decorative cards in the reference board's layout (stats,
// product, store, offer, categories, profile, notification, points), at two
// phone widths and in both themes, so the cards can be compared with the
// brand reference. Writes `build/visual/ohara_cards_*.png`; run on demand.
//
//   flutter test test/ohara_cards_visual_preview_test.dart
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

final _captureKey = GlobalKey();

Future<void> _loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  final icons = [
    if (root != null)
      '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    if (root != null)
      '$root/bin/cache/dart-sdk/bin/resources/devtools/assets/fonts/MaterialIcons-Regular.otf',
  ].where((p) => File(p).existsSync());
  if (icons.isNotEmpty) {
    await (FontLoader('MaterialIcons')
          ..addFont(
            File(icons.first)
                .readAsBytes()
                .then((b) => ByteData.view(b.buffer)),
          ))
        .load();
  }
  for (final entry in const {
    'Cairo': 'assets/fonts/Cairo-VariableFont.ttf',
    'PlayfairDisplay': 'assets/fonts/PlayfairDisplay-VariableFont.ttf',
  }.entries) {
    await (FontLoader(entry.key)
          ..addFont(
            File(entry.value).readAsBytes().then((b) => ByteData.view(b.buffer)),
          ))
        .load();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    for (final width in [360.0, 430.0]) {
      testWidgets('renders the board at ${width.toInt()} in ${mode.name}', (
        tester,
      ) async {
        await _render(
          tester,
          mode,
          width,
          const _Board(),
          'ohara_cards_${width.toInt()}_${mode.name}',
        );
      });
    }
  }
}

class _Board extends StatelessWidget {
  const _Board();

  @override
  Widget build(BuildContext context) {
    final text = context.dsText;
    Widget stat(
      OharaCardStyle style,
      IconData icon,
      String value,
      String label, {
      bool filled = true,
      OharaCorner corner = OharaCorner.topEnd,
    }) {
      final p = OharaCardPalette.of(context, style);
      return Expanded(
        child: OharaDecorativeCard(
          style: style,
          ornamentCorner: corner,
          padding: const EdgeInsets.fromLTRB(8, 14, 8, 16),
          child: Column(
            children: [
              OharaIconBadge(icon: icon, style: style, size: 44, filled: filled),
              DsGaps.vXs,
              FittedBox(
                child: Text(
                  value,
                  style: text.screenTitle.displayFamily.bold.tint(p.accentDeep),
                ),
              ),
              Text(label, style: text.labelLarge.tint(p.inkSoft)),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: context.dsColors.background,
      body: ListView(
        padding: const EdgeInsets.all(DsSpacing.md),
        children: [
          Row(
            children: [
              stat(OharaCardStyle.blossom, Icons.favorite_border_rounded, '37',
                  'عم تتابعها', corner: OharaCorner.topStart),
              DsGaps.hSm,
              stat(OharaCardStyle.lavender, Icons.people_alt_rounded, '18.4k',
                  'المتابعات'),
              DsGaps.hSm,
              stat(OharaCardStyle.satin, Icons.grid_view_rounded, '312',
                  'المنشورات', filled: false),
            ],
          ),
          DsGaps.vMd,
          OharaDecorativeCard(
            style: OharaCardStyle.offer,
            ornamentCorner: OharaCorner.topStart,
            padding: const EdgeInsets.all(DsSpacing.lg),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('خصومات مميزة',
                          style: text.cardTitle.tint(DsColors.white)),
                      Text('حتى 50%',
                          style: text.screenTitle.displayFamily.bold
                              .tint(DsColors.white)),
                      DsGaps.vSm,
                      DsButton(onPressed: () {},
                        label: 'تسوقي الآن',
                        variant: DsButtonVariant.secondary,
                        size: DsButtonSize.sm,
                      ),
                    ],
                  ),
                ),
                const OharaGiftArt(size: 96),
              ],
            ),
          ),
          DsGaps.vMd,
          OharaDecorativeCard(
            style: OharaCardStyle.pearl,
            padding: const EdgeInsets.all(DsSpacing.lg),
            child: Column(
              children: [
                const CircleAvatar(
                  radius: 34,
                  backgroundColor: DsColors.primary100,
                  child: Icon(Icons.storefront_rounded,
                      color: DsColors.primary500, size: 32),
                ),
                DsGaps.vSm,
                Text('متجر الجمال الملكي',
                    style: text.cardTitle.bold
                        .tint(OharaCardPalette.of(context, OharaCardStyle.pearl).ink)),
                Text('متجر موثوق', style: text.caption),
                DsGaps.vSm,
                DsButton(onPressed: () {},
                  label: 'زيارة المتجر',
                  variant: DsButtonVariant.secondary,
                  size: DsButtonSize.sm,
                ),
              ],
            ),
          ),
          DsGaps.vMd,
          Row(
            children: [
              for (final (style, icon, label) in const [
                (OharaCardStyle.pearl, Icons.shopping_bag_rounded, 'حقائب'),
                (OharaCardStyle.blossom, Icons.brush_rounded, 'مكياج'),
                (OharaCardStyle.lavender, Icons.checkroom_rounded, 'ملابس'),
              ]) ...[
                Expanded(
                  child: OharaDecorativeCard(
                    style: style,
                    density: OharaDecorationDensity.subtle,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Column(
                      children: [
                        OharaIconBadge(icon: icon, style: style, filled: false),
                        DsGaps.vXs,
                        Text(label, style: text.labelLarge.bold),
                      ],
                    ),
                  ),
                ),
                if (label != 'ملابس') DsGaps.hSm,
              ],
            ],
          ),
          DsGaps.vMd,
          OharaDecorativeCard(
            style: OharaCardStyle.glass,
            ornamentCorner: OharaCorner.topStart,
            child: Row(
              children: [
                const OharaIconBadge(
                  icon: Icons.notifications_none_rounded,
                  style: OharaCardStyle.glass,
                  filled: false,
                ),
                DsGaps.hMd,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('إشعار جديد', style: text.cardTitle.bold),
                      Text('قام متجر الأناقة بإضافة منتجات جديدة',
                          style: text.caption),
                    ],
                  ),
                ),
              ],
            ),
          ),
          DsGaps.vMd,
          OharaDecorativeCard(
            style: OharaCardStyle.roseGold,
            child: Row(
              children: [
                const OharaGiftArt(size: 84),
                DsGaps.hMd,
                Expanded(
                  child: Column(
                    children: [
                      Text('1200',
                          style: text.screenTitle.displayFamily.bold.tint(
                              OharaCardPalette.of(
                                      context, OharaCardStyle.roseGold)
                                  .accentDeep)),
                      Text('نقطة', style: text.labelLarge),
                      DsGaps.vXs,
                      DsButton(onPressed: () {},
                        label: 'استبدال النقاط',
                        variant: DsButtonVariant.secondary,
                        size: DsButtonSize.sm,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _render(
  WidgetTester tester,
  ThemeMode mode,
  double width,
  Widget page,
  String name,
) async {
  tester.view.physicalSize = Size(width * 3, 1000 * 3);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  // Draw shadows as the app does; the test binding flattens them by default.
  debugDisableShadows = false;
  // Restored here, not in addTearDown: the binding checks painting
  // debug variables before tear-downs run on the Flutter CI pins.
  try {

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        themeMode: mode,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        locale: const Locale('ar'),
        supportedLocales: L10nSetup.supportedLocales,
        localizationsDelegates: const [
          gen.AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: RepaintBoundary(key: _captureKey, child: page),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    await tester.runAsync(() async {
      final boundary =
          _captureKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ImageByteFormat.png);
      final dir = Directory('build/visual')..createSync(recursive: true);
      File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  } finally {
    debugDisableShadows = true;
  }
}
