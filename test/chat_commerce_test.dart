// «عرض خاص», «الرد التلقائي» and «تردّ عادةً خلال…» on the phone.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/chat/data/models/chat_message_model.dart';
import 'package:ohara/features/chat/domain/entities/chat_message_entity.dart';
import 'package:ohara/features/chat/presentation/widgets/chat_app_bar.dart';
import 'package:ohara/features/chat/presentation/widgets/chat_offer_card.dart';
import 'package:ohara/features/chat/presentation/widgets/special_offer_sheet.dart';
import 'package:ohara/features/checkout/presentation/providers/applied_coupon_provider.dart';
import 'package:ohara/l10n/app_localizations.dart';
import 'package:ohara/l10n/app_localizations_ar.dart';

Map<String, dynamic> _wire({Map<String, dynamic>? metadata}) => {
  'id': 'm1',
  'chat_id': 'c1',
  'sender_id': 'shop',
  'content': 'عرض خاص لكِ',
  'kind': 'text',
  'sent_at': '2026-11-25T10:00:00.000Z',
  'metadata': metadata,
};

void main() {
  group('reading a message', () {
    test('an offer is read from its metadata', () {
      final message = ChatMessageModel.fromJson(
        _wire(
          metadata: {
            'offer': {
              'code': 'OFFERAB12CD34',
              'discount_percent': 15,
              'expires_at': '2026-11-26T10:00:00.000Z',
            },
            'product': {'id': 'p1', 'title': 'فستان'},
          },
        ),
        currentUserId: 'me',
      );
      expect(message.offer?.code, 'OFFERAB12CD34');
      expect(message.offer?.discountPercent, 15);
      expect(message.product?.id, 'p1');
      expect(message.isAutoReply, isFalse);
    });

    test('an incomplete offer is no offer at all', () {
      final message = ChatMessageModel.fromJson(
        _wire(
          metadata: {
            'offer': {'code': 'X'},
          },
        ),
      );
      expect(message.offer, isNull);
    });

    test('an automatic reply says so', () {
      final message = ChatMessageModel.fromJson(
        _wire(metadata: {'auto_reply': true}),
      );
      expect(message.isAutoReply, isTrue);
    });
  });

  group('response time in the header', () {
    final l10n = AppLocalizationsAr();

    test('is bucketed, and silent when unknown or discouraging', () {
      expect(formatResponseTime(l10n, null), isNull);
      expect(formatResponseTime(l10n, 0.2), l10n.chatRepliesWithinMinutes);
      expect(formatResponseTime(l10n, 0.8), l10n.chatRepliesWithinHours(1));
      expect(formatResponseTime(l10n, 2.0), 'تردّ عادةً خلال ساعتين');
      expect(formatResponseTime(l10n, 30), l10n.chatRepliesWithinDay);
      expect(formatResponseTime(l10n, 72), isNull);
    });
  });

  group('the offer card', () {
    Future<ProviderContainer> pump(
      WidgetTester tester,
      ChatOfferRef offer, {
      bool isMe = false,
    }) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: Center(
                child: ChatOfferCard(offer: offer, isMe: isMe, productId: 'p1'),
              ),
            ),
          ),
          GoRoute(
            path: RoutePaths.productDetails,
            builder: (_, state) => Scaffold(
              body: Text('product ${state.uri.queryParameters['id']}'),
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            locale: const Locale('ar'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('a live offer hands its code to checkout', (tester) async {
      final container = await pump(
        tester,
        ChatOfferRef(
          code: 'OFFERAB12CD34',
          discountPercent: 20,
          expiresAt: DateTime.now().add(const Duration(hours: 5)),
        ),
      );
      expect(find.text('خصم 20%'), findsOneWidget);
      await tester.tap(find.text('اطلبيها بالعرض'));
      await tester.pumpAndSettle();
      expect(container.read(pendingOfferCodeProvider), 'OFFERAB12CD34');
      // And she is on the piece, to pick her size.
      expect(find.text('product p1'), findsOneWidget);
    });

    testWidgets('an ended offer offers nothing to press', (tester) async {
      await pump(
        tester,
        ChatOfferRef(
          code: 'OFFERAB12CD34',
          discountPercent: 20,
          expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
        ),
      );
      expect(find.text('انتهى هذا العرض'), findsOneWidget);
      expect(find.text('اطلبيها بالعرض'), findsNothing);
    });

    testWidgets('the boutique sees her own offer, without the button', (
      tester,
    ) async {
      await pump(
        tester,
        ChatOfferRef(
          code: 'OFFERAB12CD34',
          discountPercent: 10,
          expiresAt: DateTime.now().add(const Duration(days: 1)),
        ),
        isMe: true,
      );
      expect(find.text('عرض خاص أرسلتِه'), findsOneWidget);
      expect(find.text('اطلبيها بالعرض'), findsNothing);
    });
  });

  testWidgets('the offer sheet returns what she picked', (tester) async {
    SpecialOfferChoice? picked;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  picked = await SpecialOfferSheet.show(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('خصم 25%'));
    await tester.tap(find.text('أسبوع'));
    await tester.pump();
    await tester.tap(find.text('إرسال العرض'));
    await tester.pumpAndSettle();
    expect(picked, (percent: 25, hours: 168));
  });
}
