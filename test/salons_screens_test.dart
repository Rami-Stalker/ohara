// «الصالونات والجمال», drawn.
//
// The salon page and the booking screen pumped against a fake data source, in
// Arabic, at a small phone width — so a layout overflow fails here rather than
// on her phone, and the behaviour the screens promise is pinned on screen:
//
//   - a salon's own owner, previewing her page, is not offered «احجزي»;
//   - the WhatsApp number she entered is actually offered to customers;
//   - a home-only service never asks "do you want it at home?";
//   - the first free day is chosen for her.
//
// Set `SALONS_VISUAL=1` to also write `build/visual/salons_*.png`.
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/domain/pagination/paginated_data.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/core/shared/entities/user.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/features/auth/presentation/providers/auth_notifier.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/auth/presentation/providers/auth_state.dart';
import 'package:ohara/features/salons/data/datasources/salons_remote_datasource.dart';
import 'package:ohara/features/salons/domain/entities/salon.dart';
import 'package:ohara/features/salons/presentation/providers/salons_providers.dart';
import 'package:ohara/features/salons/presentation/screens/salon_booking_screen.dart';
import 'package:ohara/features/salons/presentation/screens/salon_screen.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

final _owner = User(
  id: 'u-owner',
  name: 'هبة',
  username: 'hiba',
  phone: '',
  createdAt: DateTime(2026, 1, 1),
);

final _customer = User(
  id: 'u-customer',
  name: 'ليلى',
  username: 'layla',
  phone: '',
  createdAt: DateTime(2026, 1, 1),
);

const _syp = Currency.syp;

SalonService _service(
  String id,
  String name, {
  ServiceLocation location = ServiceLocation.inSalon,
  SalonCategory category = SalonCategory.nails,
}) => SalonService(
  id: id,
  salonId: 's-1',
  name: name,
  description: 'وصف قصير للخدمة يوضح شو بتتضمن بالضبط',
  category: category,
  price: const Money(raw: '75000', currency: _syp),
  compareAtPrice: const Money(raw: '90000', currency: _syp),
  hasOffer: true,
  durationMinutes: 90,
  location: location,
);

final _salon = Salon(
  id: 's-1',
  slug: 'lamsa',
  name: 'صالون لمسة للتجميل والعناية بالأظافر',
  status: SalonStatus.active,
  governorate: 'دمشق',
  city: 'دمشق',
  district: 'المزة',
  addressLine: 'شارع الجلاء',
  landmark: 'جنب صيدلية الشفاء',
  tagline: 'أظافر، شعر، ومكياج سهرات',
  about: 'من ٢٠١٥ منستقبلكن بجو هادي ونظيف.',
  phone: '0944000000',
  whatsapp: '0944 000 001',
  rating: 4.7,
  reviewsCount: 23,
  servicesCount: 2,
  homeService: true,
  homeServiceFee: const Money(raw: '15000', currency: _syp),
  owner: _owner,
  services: [
    _service('svc-salon', 'مانيكير جل مع رسم'),
    _service(
      'svc-home',
      'مكياج عروس بالبيت',
      location: ServiceLocation.atHome,
      category: SalonCategory.makeup,
    ),
  ],
  hours: [
    for (var weekday = 0; weekday < 7; weekday++)
      SalonHours(
        weekday: weekday,
        opensAt: '10:00',
        closesAt: '20:00',
        isClosed: weekday == 5,
        breakStartsAt: weekday == 1 ? '14:00' : null,
        breakEndsAt: weekday == 1 ? '15:00' : null,
      ),
  ],
);

class _Api implements SalonsRemoteDataSource {
  @override
  Future<Salon> salon(String idOrSlug) async => _salon;

  @override
  Future<PaginatedData<SalonReview>> reviews(
    String salonId, {
    int page = 1,
  }) async => PaginatedData(
    items: [
      SalonReview(
        id: 'r-1',
        rating: 5,
        body: 'شغل نظيف وكتير لطيفين',
        user: _customer,
        createdAt: DateTime(2026, 10, 1),
      ),
    ],
    pageInfo: PageInfo.empty,
  );

  @override
  Future<List<SalonOpenDay>> openDays(
    String salonId, {
    required String serviceId,
    int days = 7,
  }) async => const [
    SalonOpenDay(date: '2026-12-01', slots: 0),
    SalonOpenDay(date: '2026-12-02', slots: 6),
    SalonOpenDay(date: '2026-12-03', slots: 3),
  ];

  @override
  Future<List<SalonSlot>> availability(
    String salonId, {
    required String serviceId,
    required String date,
  }) async => [
    for (final hour in [10, 12, 16])
      SalonSlot(
        time: '$hour:00',
        startsAt: DateTime(2026, 12, 2, hour),
        endsAt: DateTime(2026, 12, 2, hour + 1),
      ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth extends StateNotifier<AuthState> implements AuthNotifier {
  _Auth(User? user) : super(AuthState(user: user, isInitialized: true));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _captureKey = GlobalKey();

/// The bundled Cairo and the icon font, so a captured screen reads as it does
/// on a phone instead of as rows of boxes. Only needed when capturing.
Future<void> _loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  final icons = [
    if (root != null)
      '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ].where((p) => File(p).existsSync());
  if (icons.isNotEmpty) {
    await (FontLoader('MaterialIcons')..addFont(
          File(icons.first).readAsBytes().then((b) => ByteData.view(b.buffer)),
        ))
        .load();
  }
  await (FontLoader('Cairo')..addFont(
        File(
          'assets/fonts/Cairo-VariableFont.ttf',
        ).readAsBytes().then((b) => ByteData.view(b.buffer)),
      ))
      .load();
}

Future<void> _pump(WidgetTester tester, Widget page, {User? signedIn}) async {
  tester.view
    ..physicalSize = const Size(360, 780)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        salonsDataSourceProvider.overrideWithValue(_Api()),
        authNotifierProvider.overrideWith((ref) => _Auth(signedIn)),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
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
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (Platform.environment['SALONS_VISUAL'] != '1') return;
  await tester.runAsync(() async {
    final boundary =
        _captureKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ImageByteFormat.png);
    final file = File('build/visual/salons_$name.png')
      ..createSync(recursive: true);
    file.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

final _ar = gen.lookupAppLocalizations(const Locale('ar'));

void main() {
  setUpAll(() async {
    if (Platform.environment['SALONS_VISUAL'] == '1') await _loadFonts();
  });

  testWidgets('a customer can book, call and WhatsApp the salon', (
    tester,
  ) async {
    await _pump(tester, const SalonScreen(salonId: 's-1'), signedIn: _customer);

    expect(tester.takeException(), isNull);
    expect(find.text(_ar.salonBook), findsWidgets);
    expect(find.byTooltip(_ar.salonWhatsapp), findsOneWidget);
    expect(find.byTooltip(_ar.salonCall), findsOneWidget);
    await _capture(tester, 'page_customer');

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await _capture(tester, 'page_customer_scrolled');
  });

  testWidgets('her own salon is previewed without the buttons she cannot use', (
    tester,
  ) async {
    await _pump(tester, const SalonScreen(salonId: 's-1'), signedIn: _owner);

    expect(tester.takeException(), isNull);
    // A salon cannot book itself, and cannot message itself.
    expect(find.text(_ar.salonBook), findsNothing);
    expect(find.text(_ar.salonMessageSalon), findsNothing);

    // …but she can answer her reviews, from the same page.
    await tester.scrollUntilVisible(
      find.text(_ar.salonReplyToReview),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(_ar.salonReplyToReview), findsOneWidget);
    await _capture(tester, 'page_owner_reviews');
  });

  testWidgets('a home-only service does not ask whether she wants it at home', (
    tester,
  ) async {
    await _pump(
      tester,
      const SalonBookingScreen(salonId: 's-1', serviceId: 'svc-home'),
    );

    expect(tester.takeException(), isNull);
    expect(find.text(_ar.salonHomeOnlyService), findsOneWidget);
    expect(find.text(_ar.salonWantHomeService), findsNothing);
    expect(find.byType(Switch), findsNothing);
  });

  testWidgets('the first free day is chosen, and its times are shown', (
    tester,
  ) async {
    await _pump(
      tester,
      const SalonBookingScreen(salonId: 's-1', serviceId: 'svc-salon'),
    );

    expect(tester.takeException(), isNull);
    // The 1st has nothing free; the 2nd is picked for her.
    expect(find.text(_ar.salonNoTimes), findsOneWidget);
    expect(find.text(_ar.salonPickTime), findsOneWidget);
    expect(find.byType(DsChip), findsNWidgets(3));

    await tester.tap(find.byType(DsChip).first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(_ar.salonConfirmBooking), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _capture(tester, 'booking');
  });
}
