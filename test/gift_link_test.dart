// «هدية برابط» on the phone: what checkout sends, reading the link back,
// and the order card that resends it.
//
//   flutter test test/gift_link_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/features/checkout/data/models/checkout_models.dart';
import 'package:ohara/features/checkout/domain/entities/order.dart';
import 'package:ohara/features/checkout/presentation/widgets/gift_link_card.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

Widget _host(Widget child, GiftLink? link) => ProviderScope(
  overrides: [giftLinkProvider.overrideWith((ref, id) async => link)],
  child: MaterialApp(
    theme: AppTheme.light,
    locale: const Locale('ar'),
    supportedLocales: L10nSetup.supportedLocales,
    localizationsDelegates: const [
      gen.AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Scaffold(body: child),
  ),
);

void main() {
  test('a link gift sends the recipient and the governorate, no address', () {
    const gift = OrderGift(
      message: 'كل عام وأنتِ بخير',
      fromName: 'ريم',
      link: GiftLinkRecipient(
        name: ' لينا ',
        phone: '0933111222',
        governorate: 'دمشق',
        district: 'المزة',
      ),
    );
    final json = gift.toJson();
    expect(json['recipient_fills_address'], isTrue);
    expect(json['recipient_name'], 'لينا');
    expect(json['recipient_phone'], '0933111222');
    expect(json['governorate'], 'دمشق');
    expect(json['district'], 'المزة');
    expect(json.containsKey('address_line'), isFalse);
    // An ordinary gift sends none of it.
    expect(const OrderGift().toJson().containsKey('recipient_fills_address'), isFalse);
  });

  test('a placed order reads its link; any other order has none', () {
    Map<String, dynamic> order() => {
      'id': 'o1',
      'number': 'ORD-1',
      'status': 'confirmed',
      'created_at': '2026-11-26T10:00:00Z',
      'seller_orders': <dynamic>[],
    };
    final placed = PlacedOrderModel.fromJson({
      'order': order(),
      'requires_online_confirmation': false,
      'gift_link': {
        'status': 'pending',
        'url': 'https://ohara.example/gift/abc',
        'recipient_name': 'لينا',
        'expires_at': '2026-12-03T10:00:00Z',
      },
    });
    expect(placed.giftLink?.isPending, isTrue);
    expect(placed.giftLink?.url, 'https://ohara.example/gift/abc');
    final plain = PlacedOrderModel.fromJson({
      'order': order(),
      'requires_online_confirmation': false,
    });
    expect(plain.giftLink, isNull);
  });

  testWidgets('a pending link offers to send it again', (tester) async {
    await tester.pumpWidget(
      _host(
        const GiftLinkCard(orderId: 'o1'),
        GiftLink(
          status: 'pending',
          url: 'https://ohara.example/gift/abc',
          recipientName: 'لينا',
          expiresAt: DateTime(2026, 12, 3),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('بانتظار عنوان لينا'), findsOneWidget);
    expect(find.text('ابعتي الرابط'), findsOneWidget);
  });

  testWidgets('a claimed link says so and offers nothing more', (tester) async {
    await tester.pumpWidget(
      _host(
        const GiftLinkCard(orderId: 'o1'),
        GiftLink(
          status: 'claimed',
          url: 'https://ohara.example/gift/abc',
          recipientName: 'لينا',
          expiresAt: DateTime(2026, 12, 3),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('عبّت عنوانها'), findsOneWidget);
    expect(find.text('ابعتي الرابط'), findsNothing);
  });

  testWidgets('an order that is not a link gift shows no card', (tester) async {
    await tester.pumpWidget(_host(const GiftLinkCard(orderId: 'o1'), null));
    await tester.pumpAndSettle();
    expect(find.byType(SurfaceCard), findsNothing);
  });
}
