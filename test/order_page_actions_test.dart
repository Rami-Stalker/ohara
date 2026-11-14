// The order page's newer doors: when the parcel should arrive, why she is
// cancelling, and «اطلبيه مرة تانية».
//
//   1. the delivery window decodes, and an order that has passed it says so
//      and offers support rather than printing a date already gone;
//   2. cancelling asks why first, and sends the reason she picked;
//   3. a finished order offers to go into the bag again.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/failure.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/core/result/result.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/features/checkout/domain/entities/order.dart';
import 'package:ohara/features/checkout/domain/repositories/checkout_repository.dart';
import 'package:ohara/features/checkout/presentation/order_labels.dart';
import 'package:ohara/features/checkout/presentation/providers/checkout_providers.dart';
import 'package:ohara/features/checkout/presentation/screens/order_detail_screen.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

final _ar = gen.lookupAppLocalizations(const Locale('ar'));

const _syp = Currency.syp;
const _zero = Money(raw: '0', currency: _syp);
Money _money(String raw) => Money(raw: raw, currency: _syp);

OrderDetail _order({
  required OrderStatus status,
  required SellerOrderStatus parcel,
  DeliveryWindow? window,
}) => OrderDetail(
  id: 'o-1',
  number: 'REEM-2001',
  status: status,
  itemsSubtotal: _money('30000'),
  discountTotal: _zero,
  shippingTotal: _zero,
  walletApplied: _zero,
  grandTotal: _money('30000'),
  fxRate: '1',
  fxFrozenAt: DateTime(2026, 11, 1),
  sellersCount: 1,
  itemsCount: 1,
  createdAt: DateTime(2026, 11, 1),
  deliveryWindow: window,
  shipping: const OrderShipping(
    recipientName: 'ريم الحسن',
    recipientPhone: '+963900000000',
    governorate: 'دمشق',
    city: 'المزة',
    addressLine: 'شارع الجلاء',
  ),
  sellerOrders: [
    SellerOrder(
      id: 'so-1',
      number: 'REEM-2001-1',
      sellerId: 's-1',
      sellerName: 'أتيليه لجين',
      status: parcel,
      itemsSubtotal: _money('30000'),
      discountTotal: _zero,
      shippingCost: _zero,
      items: [
        OrderItemLine(
          id: 'l-1',
          title: 'فستان سهرة',
          sellerName: 'أتيليه لجين',
          quantity: 1,
          unitPrice: _money('30000'),
          lineTotal: _money('30000'),
        ),
      ],
    ),
  ],
);

Future<void> _pump(WidgetTester tester, _FakeCheckout checkout) async {
  // Wide, because the test font draws every glyph a full em square.
  tester.view.physicalSize = const Size(2400, 6000);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [checkoutRepositoryProvider.overrideWithValue(checkout)],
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
        home: const OrderDetailScreen(orderId: 'o-1'),
      ),
    ),
  );
  await _settle(tester);
}

/// The page polls while an order is in flight, so it never "settles"; a few
/// bounded pumps are enough for the order to load and sheets to open.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Unmounts the page so its polling timer is cancelled before the test ends.
Future<void> _unmount(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox.shrink());

void main() {
  test('the delivery window decodes, and tolerates its absence', () {
    final window = DeliveryWindow.tryFromJson({
      'from': '2026-11-02T09:00:00.000Z',
      'to': '2026-11-04T09:00:00.000Z',
      'late': false,
    });
    expect(window?.to.isAfter(window.from), isTrue);
    expect(window?.late, isFalse);
    expect(DeliveryWindow.tryFromJson(null), isNull);
    expect(DeliveryWindow.tryFromJson({'from': 'nonsense'}), isNull);
  });

  group('the tracking steps speak Arabic', () {
    final ar = _ar;
    OrderEvent step({
      String title = 'Status changed',
      String? to,
      String? parcel,
      String? actor,
      String? description,
    }) => OrderEvent(
      id: 'e',
      title: title,
      description: description,
      toStatus: to,
      sellerOrderId: parcel,
      actorRole: actor,
      createdAt: DateTime(2026, 11, 1),
    );

    test('a parcel step is named by the parcel state, never its English', () {
      expect(
        ar.orderEventTitle(
          step(title: 'Preparing', to: 'PREPARING', parcel: 'so-1'),
        ),
        ar.parcelStatePreparing,
      );
      expect(
        ar.orderEventTitle(
          step(title: 'Handed over', to: 'HANDED_TO_COURIER', parcel: 'so-1'),
        ),
        ar.parcelStateHandedToCourier,
      );
    });

    test('a note in English becomes a plain update; Arabic notes stay', () {
      expect(
        ar.orderEventTitle(step(title: 'Partial return')),
        ar.orderTimelineUpdate,
      );
      expect(
        ar.orderEventTitle(step(title: 'ملاحظة من الدعم')),
        'ملاحظة من الدعم',
      );
    });

    test('an English description is not shown in Arabic', () {
      expect(
        ar.orderEventDescription(
          step(to: 'PREPARING', parcel: 'so-1', description: 'Seller started'),
        ),
        isNull,
      );
    });

    test('the payment sweep reads as expired, not as her cancelling', () {
      final expired = step(
        to: 'CANCELLED_BY_CUSTOMER',
        parcel: 'so-1',
        actor: 'SYSTEM',
      );
      expect(ar.orderEventTitle(expired), ar.orderTimelineCancelled);
      expect(ar.orderEventDescription(expired), ar.orderTimelinePaymentExpired);
    });
  });

  testWidgets('a late order apologises and offers support', (tester) async {
    await _pump(
      tester,
      _FakeCheckout(
        _order(
          status: OrderStatus.confirmed,
          parcel: SellerOrderStatus.inTransit,
          window: DeliveryWindow(
            from: DateTime(2026, 11, 2),
            to: DateTime(2026, 11, 4),
            late: true,
          ),
        ),
      ),
    );

    expect(find.text(_ar.orderEtaLate), findsOneWidget);
    expect(find.text(_ar.orderEtaLateBody), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('an on-time order shows when it should arrive', (tester) async {
    await _pump(
      tester,
      _FakeCheckout(
        _order(
          status: OrderStatus.confirmed,
          parcel: SellerOrderStatus.inTransit,
          window: DeliveryWindow(
            from: DateTime(2026, 11, 2),
            to: DateTime(2026, 11, 4),
          ),
        ),
      ),
    );

    expect(find.text(_ar.orderEtaTitle), findsOneWidget);
    expect(find.textContaining('بين'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('cancelling asks why, and sends the answer', (tester) async {
    final checkout = _FakeCheckout(
      _order(
        status: OrderStatus.confirmed,
        parcel: SellerOrderStatus.preparing,
      ),
    );
    await _pump(tester, checkout);

    await tester.tap(find.text(_ar.checkoutCancelOrder));
    await _settle(tester);
    expect(find.text(_ar.cancelReasonTitle), findsOneWidget);

    await tester.tap(find.text(_ar.cancelReasonMistake));
    await _settle(tester);
    // The dialog's button carries the same words as the page's; it is the
    // one on top.
    await tester.tap(find.text(_ar.orderCancelConfirm).last);
    await _settle(tester);

    expect(checkout.cancelReasons, [_ar.cancelReasonMistake]);
    await _unmount(tester);
  });

  testWidgets('a delivered order offers to order it again', (tester) async {
    await _pump(
      tester,
      _FakeCheckout(
        _order(
          status: OrderStatus.delivered,
          parcel: SellerOrderStatus.delivered,
        ),
      ),
    );

    expect(find.text(_ar.orderReorder), findsOneWidget);
    expect(find.text(_ar.orderEtaTitle), findsNothing);
    await _unmount(tester);
  });
}

class _FakeCheckout implements CheckoutRepository {
  _FakeCheckout(this._order);

  final OrderDetail _order;
  final cancelReasons = <String?>[];

  @override
  Future<Result<OrderDetail>> getOrder(String id) async => Success(_order);

  @override
  Future<Result<OrderDetail>> cancelOrder(String id, {String? reason}) async {
    cancelReasons.add(reason);
    return Success(_order);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Future.value(const Error<Never>(ServerFailure('not used in this test')));
}
