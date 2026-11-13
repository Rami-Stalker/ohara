// Renders the shopper-facing screens dressed in OHARA's decorative cards from
// fixed data: the home's departments, flash deals, featured boutiques,
// membership and notifications; the catalogue grid; the departments page.
// Two phone widths, both themes. Writes `build/visual/home_cards_*.png`; run
// on demand.
//
//   flutter test test/home_cards_visual_preview_test.dart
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
import 'package:ohara/core/shared/entities/brand.dart';
import 'package:ohara/core/shared/entities/category.dart';
import 'package:ohara/core/shared/entities/loyalty.dart';
import 'package:ohara/core/shared/entities/product.dart';
import 'package:ohara/core/shared/entities/seller_offer.dart';
import 'package:ohara/core/shared/entities/user.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/features/catalog/domain/entities/category_node.dart';
import 'package:ohara/features/catalog/presentation/providers/categories_provider.dart';
import 'package:ohara/features/home/domain/entities/featured_store.dart';
import 'package:ohara/features/home/domain/entities/flash_deal.dart';
import 'package:ohara/features/home/domain/entities/home_category.dart';
import 'package:ohara/features/home/domain/entities/home_content.dart';
import 'package:ohara/features/home/domain/entities/home_notification.dart';
import 'package:ohara/features/home/domain/repositories/home_content_repository.dart';
import 'package:ohara/features/home/domain/usecases/get_home_content_usecase.dart';
import 'package:ohara/features/home/presentation/providers/home_content_notifier.dart';
import 'package:ohara/features/home/presentation/providers/home_content_provider.dart';
import 'package:ohara/features/home/presentation/screens/categories_screen.dart';
import 'package:ohara/features/home/presentation/widgets/home_categories_showcase.dart';
import 'package:ohara/features/home/presentation/widgets/home_featured_stores.dart';
import 'package:ohara/features/home/presentation/widgets/home_flash_deals.dart';
import 'package:ohara/features/home/presentation/widgets/home_loyalty_card.dart';
import 'package:ohara/features/home/presentation/widgets/home_notifications_summary.dart';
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

final _seller = User(
  id: 's1',
  name: 'بوتيك ياسمين',
  username: 'yasmine',
  phone: '+963000000000',
  createdAt: DateTime(2026),
);

const _category = Category(
  id: 'c1',
  slug: 'dresses',
  nameAr: 'فساتين',
  nameEn: 'Dresses',
  level: 3,
);

Product _product(String id, String title, int price, {int? was}) => Product(
  id: id,
  slug: id,
  title: title,
  description: 'قطعة من تشكيلة الموسم.',
  category: _category,
  brand: const Brand(id: 'b1', slug: 'o', nameAr: 'أوهارا', nameEn: 'Ohara'),
  createdAt: DateTime(2026, 8),
  rating: 4.8,
  reviewsCount: 18,
  offers: [
    SellerOffer(
      id: 'o$id',
      seller: _seller,
      status: OfferStatus.active,
      stock: 5,
      price: Money(raw: '$price', currency: Currency.syp),
      compareAtPrice: was == null
          ? null
          : Money(raw: '$was', currency: Currency.syp),
    ),
  ],
);

final _products = [
  _product('1', 'عطر زهري فاخر', 450000, was: 600000),
  _product('2', 'فستان سهرة مطرّز', 850000),
  _product('3', 'حقيبة جلد وردية', 320000),
  _product('4', 'حذاء كعب ساتان', 280000, was: 350000),
];

final _content = HomeContent(
  featuredCategories: const [
    HomeCategory(id: 'c1', slug: 'bags', label: 'حقائب',
        imageUrl: 'https://example.invalid/c1.jpg', productCount: 412),
    HomeCategory(id: 'c2', slug: 'makeup', label: 'مكياج',
        imageUrl: 'https://example.invalid/c2.jpg', productCount: 238),
    HomeCategory(id: 'c3', slug: 'perfume', label: 'عطور',
        imageUrl: 'https://example.invalid/c3.jpg', productCount: 129,
        isFeatured: true),
    HomeCategory(id: 'c4', slug: 'dresses', label: 'ملابس',
        imageUrl: 'https://example.invalid/c4.jpg', productCount: 1290),
  ],
  flashDeals: [
    FlashDeal(product: _products[0], soldCount: 34, totalQuantity: 50),
    FlashDeal(product: _products[3], soldCount: 12, totalQuantity: 40),
  ],
  featuredStores: const [
    FeaturedStore(
      id: 's1',
      name: 'متجر الجمال الملكي',
      tagline: 'عطور ومستحضرات فاخرة',
      logoUrl: '',
      coverUrl: '',
      isVerified: true,
      rating: 4.8,
      previewImages: ['a', 'b', 'c'],
    ),
  ],
  loyalty: const LoyaltySummary(
    points: 1200,
    tier: LoyaltyTier.gold,
    nextTier: LoyaltyTier.platinum,
    pointsToNextTier: 300,
    availableCoupons: 3,
    rewardHint: 'باقي ٣٠٠ نقطة على البلاتيني',
  ),
  notifications: const NotificationSummary(
    unreadCount: 3,
    previews: [
      HomeNotificationPreview(
        id: 'n1',
        kind: HomeNotificationKind.social,
        title: 'قام متجر الأناقة بإضافة منتجات جديدة',
        timeAgo: 'منذ ٥ دقائق',
      ),
      HomeNotificationPreview(
        id: 'n2',
        kind: HomeNotificationKind.order,
        title: 'طلبك في الطريق إليكِ',
        timeAgo: 'منذ ساعة',
        unread: false,
      ),
    ],
  ),
);

final class _Repo implements HomeContentRepository {
  @override
  Future<Result<HomeContent>> getHomeContent() async => Success(_content);
}

final _departments = [
  for (final (slug, ar) in const [
    ('dresses', 'فساتين سهرة'),
    ('beauty', 'تجميل وعناية'),
    ('bags', 'حقائب'),
    ('jewellery', 'مجوهرات'),
    ('gifts', 'هدايا'),
    ('shoes', 'أحذية'),
  ])
    CategoryNode(
      category: Category(
        id: slug,
        slug: slug,
        nameAr: ar,
        nameEn: slug,
        level: 2,
      ),
      path: [ar],
    ),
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
    for (final width in [360.0, 430.0]) {
      final tag = '${width.toInt()}_${mode.name}';
      testWidgets('renders the home at $tag', (tester) async {
        await _render(
          tester,
          mode,
          Size(width, 2000),
          Builder(
            builder: (context) => Scaffold(
              backgroundColor: context.dsColors.background,
              body: ListView(
                children: [
                  DsGaps.vLg,
                  const HomeCategoriesShowcase(),
                  DsGaps.vLg,
                  const HomeFlashDeals(),
                  DsGaps.vLg,
                  const HomeFeaturedStores(),
                  DsGaps.vLg,
                  const HomeLoyaltyCard(),
                  DsGaps.vLg,
                  const HomeNotificationsSummary(),
                  DsGaps.vLg,
                ],
              ),
            ),
          ),
          'home_cards_home_$tag',
        );
      });

      testWidgets('renders the catalogue grid at $tag', (tester) async {
        await _render(
          tester,
          mode,
          Size(width, 900),
          Builder(
            builder: (context) => Scaffold(
              backgroundColor: context.dsColors.background,
              body: CustomScrollView(
                slivers: [
                  const SliverToBoxAdapter(child: DsGaps.vLg),
                  SliverProductGrid(products: _products),
                ],
              ),
            ),
          ),
          'home_cards_grid_$tag',
        );
      });

      testWidgets('renders the departments page at $tag', (tester) async {
        await _render(
          tester,
          mode,
          Size(width, 1000),
          const CategoriesScreen(),
          'home_cards_departments_$tag',
        );
      });
    }
  }
}

Future<void> _render(
  WidgetTester tester,
  ThemeMode mode,
  Size size,
  Widget page,
  String name,
) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  debugDisableShadows = false;
  // Restored here, not in addTearDown: the binding checks painting
  // debug variables before tear-downs run on the Flutter CI pins.
  try {

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          homeContentNotifierProvider.overrideWith(
            (ref) => HomeContentNotifier(GetHomeContentUseCase(_Repo()))..load(),
          ),
          categoryTreeProvider.overrideWith((ref) async => _departments),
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
  } finally {
    debugDisableShadows = true;
  }
}
