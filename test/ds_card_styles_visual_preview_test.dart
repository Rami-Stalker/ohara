// Renders Ohara's card styles to PNGs so the family can be eyeballed side by
// side: every [DsCardStyle] at each [DsOrnamentDensity], in both themes.
// Writes `build/visual/ds_card_styles_*.png`; run on demand.
//
//   flutter test test/ds_card_styles_visual_preview_test.dart
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/design_system/design_system.dart';

final _captureKey = GlobalKey();

Future<void> _loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  final icons = [
    if (root != null)
      '$root/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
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

const _icons = [
  Icons.favorite_border_rounded,
  Icons.people_alt_rounded,
  Icons.shopping_bag_outlined,
  Icons.photo_library_outlined,
  Icons.local_florist_outlined,
  Icons.diamond_outlined,
  Icons.auto_awesome_rounded,
  Icons.style_outlined,
  Icons.table_rows_outlined,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    for (final density in [DsOrnamentDensity.rich, DsOrnamentDensity.quiet]) {
      testWidgets('renders styles ${density.name} in ${mode.name}', (
        tester,
      ) async {
        await _render(
          tester,
          mode,
          _Gallery(density: density),
          'ds_card_styles_${density.name}_${mode.name}',
        );
      });
    }
  }
}

class _Gallery extends StatelessWidget {
  const _Gallery({required this.density});

  final DsOrnamentDensity density;

  @override
  Widget build(BuildContext context) {
    const styles = DsCardStyle.values;
    return Scaffold(
      backgroundColor: context.dsColors.background,
      body: Padding(
        padding: const EdgeInsets.all(DsSpacing.lg),
        child: GridView.count(
          crossAxisCount: 3,
          mainAxisSpacing: DsSpacing.md,
          crossAxisSpacing: DsSpacing.sm,
          childAspectRatio: 0.78,
          children: [
            for (var i = 0; i < styles.length; i++)
              DsSoftFrame(
                style: styles[i],
                density: density,
                padding: const EdgeInsets.all(DsSpacing.xs),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    DsIconHalo(
                      icon: _icons[i],
                      style: styles[i],
                      size: 34,
                      accent: DsHaloAccent.values[i % 4],
                    ),
                    DsGaps.vXxs,
                    DsFigure(
                      '${(i + 1) * 137}',
                      style: styles[i],
                      textStyle: context.dsText.sectionTitle.displayFamily.bold
                          .copyWith(height: 1),
                    ),
                    DsGaps.vXs,
                    DsHeartDivider(
                      color: DsCardRecipe.of(context, styles[i]).ink,
                      heartSize: 8,
                      width: 64,
                    ),
                    DsGaps.vXs,
                    Text(
                      styles[i].name,
                      style: context.dsText.caption.copyWith(
                        color: DsCardRecipe.of(context, styles[i]).inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> _render(
  WidgetTester tester,
  ThemeMode mode,
  Widget page,
  String name,
) async {
  tester.view.physicalSize = const Size(1125, 1650);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      themeMode: mode,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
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
}
