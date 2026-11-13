// Renders the home page's merchandising sections (hero, departments, featured
// boutiques, membership) and the department cards to PNGs, from fixed data,
// so their dress can be eyeballed without a session. Writes
// `build/visual/home_luxe_*.png`; run on demand.
//
//   flutter test test/home_luxe_visual_preview_test.dart
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/core/result/result.dart';
import 'package:ohara/core/shared/entities/loyalty.dart';
import 'package:ohara/features/home/domain/entities/featured_store.dart';
import 'package:ohara/features/home/domain/entities/hero_banner.dart';
import 'package:ohara/features/home/domain/entities/home_category.dart';
import 'package:ohara/features/home/domain/entities/home_content.dart';
import 'package:ohara/features/home/domain/repositories/home_content_repository.dart';
import 'package:ohara/features/home/domain/usecases/get_home_content_usecase.dart';
import 'package:ohara/features/home/presentation/providers/home_content_notifier.dart';
import 'package:ohara/features/home/presentation/providers/home_content_provider.dart';
import 'package:ohara/features/home/presentation/widgets/home_categories_showcase.dart';
import 'package:ohara/features/home/presentation/widgets/home_featured_stores.dart';
import 'package:ohara/features/home/presentation/widgets/home_hero_carousel.dart';
import 'package:ohara/features/home/presentation/widgets/home_loyalty_card.dart';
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

const _content = HomeContent(
  heroBanners: [
    HeroBanner(
      id: 'h1',
      kind: HeroBannerKind.seasonal,
      eyebrow: 'مجموعة الربيع',
      title: 'أزهار الكرز على الحرير',
      subtitle: 'قطع جديدة من بوتيكات دمشق',
      ctaLabel: 'اكتشفي',
      imageUrl: 'https://example.invalid/hero.jpg',
    ),
  ],
  featuredCategories: [
    HomeCategory(
      id: 'c1',
      slug: 'evening-dresses',
      label: 'فساتين سهرة',
      imageUrl: 'https://example.invalid/c1.jpg',
      productCount: 412,
      isFeatured: true,
    ),
    HomeCategory(
      id: 'c2',
      slug: 'abayas',
      label: 'عبايات',
      imageUrl: 'https://example.invalid/c2.jpg',
      productCount: 238,
    ),
    HomeCategory(
      id: 'c3',
      slug: 'beauty',
      label: 'تجميل',
      imageUrl: 'https://example.invalid/c3.jpg',
      productCount: 1290,
    ),
  ],
  featuredStores: [
    FeaturedStore(
      id: 's1',
      name: 'بوتيك ياسمين',
      tagline: 'فساتين سهرة وعبايات مطرّزة يدوياً',
      logoUrl: '',
      coverUrl: 'https://example.invalid/cover.jpg',
      isVerified: true,
      rating: 4.8,
      previewImages: [
        'https://example.invalid/p1.jpg',
        'https://example.invalid/p2.jpg',
        'https://example.invalid/p3.jpg',
      ],
    ),
  ],
  loyalty: LoyaltySummary(
    points: 2450,
    tier: LoyaltyTier.gold,
    nextTier: LoyaltyTier.platinum,
    pointsToNextTier: 550,
    availableCoupons: 3,
    rewardHint: 'باقي ٥٥٠ نقطة على البلاتيني',
  ),
);

final class _Repo implements HomeContentRepository {
  @override
  Future<Result<HomeContent>> getHomeContent() async =>
      const Success(_content);
}

const _departments = [
  'فساتين سهرة',
  'عبايات وشالات',
  'تجميل وعناية',
  'عطور',
  'حقائب',
  'مجوهرات وإكسسوار',
  'أطفال',
  'ملابس نوم',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => Directory.systemTemp.createTempSync('ohara').path,
        );
    await _loadFonts();
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('renders the home sections in ${mode.name}', (tester) async {
      await _render(
        tester,
        mode,
        Builder(
          builder: (context) => Scaffold(
            backgroundColor: context.dsColors.background,
            body: ListView(
              children: const [
                DsGaps.vLg,
                HomeHeroCarousel(),
                DsGaps.vLg,
                HomeCategoriesShowcase(),
                DsGaps.vLg,
                HomeFeaturedStores(),
                DsGaps.vLg,
                HomeLoyaltyCard(),
              ],
            ),
          ),
        ),
        'home_luxe_sections_${mode.name}',
      );
    });

    testWidgets('renders department cards in ${mode.name}', (tester) async {
      await _render(
        tester,
        mode,
        Builder(
          builder: (context) => Scaffold(
            backgroundColor: context.dsColors.background,
            body: GridView.count(
              padding: const EdgeInsets.all(DsSpacing.lg),
              crossAxisCount: 2,
              mainAxisSpacing: DsSpacing.md,
              crossAxisSpacing: DsSpacing.md,
              childAspectRatio: 0.95,
              children: [
                for (var i = 0; i < _departments.length; i++)
                  _Department(name: _departments[i], index: i),
              ],
            ),
          ),
        ),
        'home_luxe_departments_${mode.name}',
      );
    });
  }
}

/// The departments grid's card, as `categories_screen.dart` builds it.
class _Department extends StatelessWidget {
  const _Department({required this.name, required this.index});

  final String name;
  final int index;

  @override
  Widget build(BuildContext context) {
    final motif = DsCategoryMotif.of(name, index: index);
    final recipe = DsCardRecipe.of(context, motif.style);
    return DsSoftFrame(
      style: motif.style,
      ornaments: motif.ornaments,
      padding: const EdgeInsets.all(DsSpacing.sm),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          DsIconHalo(
            icon: motif.icon,
            style: motif.style,
            size: DsSizes.avatarLg,
            accent: DsHaloAccent.values[1 + index % 3],
          ),
          DsGaps.vSm,
          Text(name, style: context.dsText.tileTitle.bold.tint(recipe.ink)),
          DsGaps.vXxs,
          Text(
            'جديد · الأكثر طلباً · تخفيضات',
            style: context.dsText.caption.tint(recipe.inkSoft),
          ),
        ],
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
  tester.view.physicalSize = Size(1170, name.contains('sections') ? 4200 : 2532);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        homeContentNotifierProvider.overrideWith(
          (ref) => HomeContentNotifier(GetHomeContentUseCase(_Repo()))..load(),
        ),
      ],
      child: MaterialApp(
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
    ),
  );
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }

  await tester.runAsync(() async {
    final boundary =
        _captureKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ImageByteFormat.png);
    final dir = Directory('build/visual')..createSync(recursive: true);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 10));
}
