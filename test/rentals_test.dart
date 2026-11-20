// «تأجير الفساتين والأزياء» and the salon/rental apps, pinned where they can
// drift quietly.
//
// The availability rule is the server's and is raced there against real
// Postgres. What is pinned here is the client's half of the contracts that
// cross the wire, and the choice of which app an account opens:
//
//   1. the decoders, which must be total;
//   2. the two directory queries, because the API refuses any field it does
//      not know — a shop query carrying `size` is a 400, not an ignored key;
//   3. the calendar's own "is this range free" answer, cleaning days included;
//   4. which app a seller lands in, by the kind of business she runs;
//   5. the rental share links and the notification deep link.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ohara/core/experience/role_experience.dart';
import 'package:ohara/core/router/app_router_provider.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/shared/entities/user.dart';
import 'package:ohara/core/shared/models/user_model.dart';
import 'package:ohara/core/shared/services/share_links.dart';
import 'package:ohara/features/rentals/data/datasources/rentals_remote_datasource.dart';
import 'package:ohara/features/rentals/data/models/rental_models.dart';
import 'package:ohara/features/rentals/domain/entities/rental.dart';
import 'package:ohara/features/rentals/presentation/widgets/rental_labels.dart';
import 'package:ohara/features/rentals/presentation/widgets/rental_widgets.dart';
import 'package:ohara/l10n/app_localizations.dart';

final _ar = lookupAppLocalizations(const Locale('ar'));

Map<String, dynamic> _money(String amount) => {'amount': amount, 'currency': 'SYP'};

void main() {
  group('decoding', () {
    test('a piece card decodes without the page fields', () {
      final item = rentalItemFromJson({
        'id': 'i-1',
        'shop_id': 's-1',
        'title': 'فستان سهرة',
        'category': 'EVENING_DRESS',
        'price': _money('150000'),
        'deposit': _money('200000'),
        'base_period_days': 3,
        'sizes': ['38', '40'],
      });
      expect(item.category, RentalCategory.eveningDress);
      expect(item.sizes, ['38', '40']);
      expect(item.variants, isEmpty);
      expect(item.extraDayPrice, isNull);
      expect(item.isActive, isTrue);
    });

    test('an unknown category reads as other, an unknown status as requested', () {
      expect(RentalCategory.fromWire('SPACESUIT'), RentalCategory.other);
      expect(RentalBookingStatus.fromWire(null), RentalBookingStatus.requested);
      expect(RentalShopStatus.fromWire(null), RentalShopStatus.draft);
    });

    test('a rental decodes its money, flags and the shop-only customer block', () {
      final booking = rentalBookingFromJson({
        'id': 'b-1',
        'reference': 'RT-ABC234',
        'status': 'PICKED_UP',
        'shop_id': 's-1',
        'item_id': 'i-1',
        'variant_id': 'v-1',
        'item_title': 'فستان',
        'size': '38',
        'start_date': '2026-12-24',
        'end_date': '2026-12-26',
        'rental_days': 3,
        'rental_price': _money('150000'),
        'delivery_fee': _money('0'),
        'total': _money('150000'),
        'deposit': _money('200000'),
        'late_fee': _money('0'),
        'deposit_deduction': _money('0'),
        'fulfilment': 'PICKUP',
        'is_overdue': true,
        'can_cancel': false,
        'can_reschedule': false,
        'can_review': false,
        'customer': null,
        'created_at': '2026-12-01T10:00:00Z',
      });
      expect(booking.status, RentalBookingStatus.pickedUp);
      expect(booking.isOverdue, isTrue);
      expect(booking.customer, isNull);
      expect(booking.deposit.format(), isNotEmpty);
      expect(RentalLabels.hint(_ar, booking), _ar.rentalHintOverdue);
    });
  });

  group('directory queries', () {
    const filters = RentalFilters(
      query: 'سهرة',
      category: RentalCategory.eveningDress,
      size: '38',
      startDate: '2026-12-24',
      endDate: '2026-12-26',
      maxPrice: 200000,
      sort: 'price_asc',
    );

    test('pieces carry the size, the dates and the price', () {
      expect(filters.toItemQuery(), {
        'q': 'سهرة',
        'category': 'EVENING_DRESS',
        'size': '38',
        'start_date': '2026-12-24',
        'end_date': '2026-12-26',
        'max_price': 200000,
        'sort': 'price_asc',
      });
    });

    test('shops never carry a field the shop endpoint would refuse', () {
      final query = filters.toShopQuery();
      expect(query.keys, isNot(contains('size')));
      expect(query.keys, isNot(contains('start_date')));
      expect(query.keys, isNot(contains('max_price')));
      // `popular` is a piece sort; a shop query must not send it.
      expect(const RentalFilters(sort: 'popular').toShopQuery(), isEmpty);
    });

    test('one date alone is not a range and is not sent', () {
      const half = RentalFilters(startDate: '2026-12-24');
      expect(half.toItemQuery().containsKey('start_date'), isFalse);
    });

    test('a cleared extra-day price is sent as null, not left out', () {
      const draft = RentalItemDraft(
        title: 'x',
        category: RentalCategory.other,
        price: 1,
        variants: [RentalVariantDraft(size: 'S', quantity: 1)],
      );
      final json = draft.toJson();
      expect(json.containsKey('extra_day_price'), isTrue);
      expect(json['extra_day_price'], isNull);
    });
  });

  group('the calendar', () {
    RentalCalendar calendar(List<int> free, {int buffer = 1}) => RentalCalendar(
          from: '2026-12-01',
          today: '2026-11-30',
          cleaningBufferDays: buffer,
          days: [
            for (var i = 0; i < free.length; i += 1)
              RentalCalendarDay(
                date: '2026-12-${(i + 1).toString().padLeft(2, '0')}',
                open: true,
                canStart: true,
              ),
          ],
          variants: [RentalCalendarVariant(id: 'v', size: '38', quantity: 1, free: free)],
        );

    test('a range is free only if its cleaning days are free too', () {
      // Free on the 1st–3rd, taken on the 4th.
      final c = calendar([1, 1, 1, 0, 1]);
      expect(c.isFree('v', '2026-12-01', '2026-12-02'), isTrue);
      // Returned on the 3rd needs the 4th for cleaning — which is taken.
      expect(c.isFree('v', '2026-12-01', '2026-12-03'), isFalse);
      expect(calendar([1, 1, 1, 0, 1], buffer: 0).isFree('v', '2026-12-01', '2026-12-03'), isTrue);
    });

    test('a piece with no extra-day price is capped at its base period', () {
      const capped = RentalCalendar(
        from: '',
        today: '',
        days: [],
        variants: [],
        maxRentalDays: 7,
        basePeriodDays: 3,
        hasExtraDays: false,
      );
      expect(capped.longestRental, 3);
    });

    testWidgets('tapping a free day then a later one selects the range', (tester) async {
      String? start;
      String? end;
      final c = calendar([1, 1, 1, 1, 1, 1, 1], buffer: 0);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => SingleChildScrollView(
                child: RentalRangeCalendar(
                  calendar: c,
                  variantId: 'v',
                  start: start,
                  end: end,
                  onChanged: (s, e) => setState(() {
                    start = s;
                    end = e;
                  }),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('2'));
      await tester.pump();
      expect(start, '2026-12-02');
      expect(end, isNull);
      await tester.tap(find.text('4'));
      await tester.pump();
      expect(end, '2026-12-04');
    });
  });

  group('which app an account opens', () {
    test('a seller opens the app for the business she runs', () {
      expect(AppRoleExperience.forUser(UserRole.seller, BusinessKind.store).role, ExperienceRole.seller);
      expect(AppRoleExperience.forUser(UserRole.seller, BusinessKind.salon).role, ExperienceRole.salon);
      expect(AppRoleExperience.forUser(UserRole.seller, BusinessKind.rental).role, ExperienceRole.rental);
    });

    test('the business kind never turns a shopper or staff into a business', () {
      expect(AppRoleExperience.forUser(UserRole.customer, BusinessKind.salon).role, ExperienceRole.buyer);
      expect(AppRoleExperience.forUser(UserRole.admin, BusinessKind.rental).role, ExperienceRole.admin);
    });

    test('each business app lands on its own dashboard', () {
      expect(AppRoleExperience.salon.defaultPath, RoutePaths.salonWorkspace);
      expect(AppRoleExperience.rental.defaultPath, RoutePaths.rentalWorkspace);
      expect(AppRoleExperience.salon.navigation.map((n) => n.path), contains(RoutePaths.salonQueue));
      expect(AppRoleExperience.rental.navigation.map((n) => n.path), contains(RoutePaths.rentalWardrobe));
    });

    test('the business kind survives the session round trip', () {
      final user = UserModel.fromJson({
        'id': 'u',
        'name': 'لمى',
        'role': 'seller',
        'business_kind': 'rental',
        'seller_verified_at': '2026-11-01T00:00:00Z',
        'created_at': '2026-01-01T00:00:00Z',
      });
      final again = UserModel.fromJson(user.toJson());
      expect(again.businessKind, BusinessKind.rental);
      expect(again.sellerVerifiedAt, isNotNull);
      expect(user.copyWith(name: 'x').businessKind, BusinessKind.rental);
    });
  });

  group('links', () {
    test('a shared shop and a shared piece open in the app', () {
      expect(ShareLinks.routeFor(Uri.parse('https://x.test/rentals/bayt-alfasatin')), '/rentals/bayt-alfasatin');
      expect(ShareLinks.routeFor(Uri.parse('https://x.test/rental-items/abc')), '/rental-items/abc');
      expect(ShareLinks.rentalItem('abc'), endsWith('/rental-items/abc'));
    });

    test('a rental notification opens the rental, not the 404 page', () {
      expect(deepLinkPath(Uri.parse('reem://rental-bookings/b-1')), RoutePaths.rentalBookingOf('b-1'));
    });
  });
}
