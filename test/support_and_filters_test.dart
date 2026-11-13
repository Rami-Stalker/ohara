// «الدعم الفني» and the product filter row, pinned where they can drift.
//
//   1. the support decoder, which must be total and keep whose message is
//      whose, and the reply notification's deep link, which must land on the
//      conversation;
//   2. the conversation page, which must draw the team's answer and send her
//      reply as one write;
//   3. the filter query, which must send nothing for an untouched listing —
//      so a department asks exactly what it asked before filters existed;
//   4. the filter row, which must hand back each change she makes.
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/core/router/app_router_provider.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/catalog/domain/entities/size_chart.dart';
import 'package:ohara/features/discovery/data/models/product_filters_query.dart';
import 'package:ohara/features/discovery/domain/entities/product_filters.dart';
import 'package:ohara/features/discovery/presentation/widgets/product_filter_bar.dart';
import 'package:ohara/features/product_details/presentation/widgets/product_size_guide.dart';
import 'package:ohara/features/settings/domain/entities/notification_entity.dart';
import 'package:ohara/features/settings/presentation/notification_destination.dart';
import 'package:ohara/features/support/data/datasources/support_remote_datasource.dart';
import 'package:ohara/features/support/data/models/support_models.dart';
import 'package:ohara/features/support/domain/entities/support_ticket.dart';
import 'package:ohara/features/support/presentation/providers/support_providers.dart';
import 'package:ohara/features/support/presentation/screens/support_ticket_screen.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

final _ar = gen.lookupAppLocalizations(const Locale('ar'));

/// What `SupportService.detail` sends for a ticket support has answered.
Map<String, dynamic> _ticketWire() => {
  'id': 'tk-1',
  'subject': 'الطلب ORD-7',
  'status': 'PENDING',
  'priority': 'NORMAL',
  'category': 'order',
  'messages_count': 2,
  'last_message_at': '2026-11-01T10:05:00.000Z',
  'created_at': '2026-11-01T10:00:00.000Z',
  'messages': [
    {
      'id': 'm-1',
      'body': 'طلبي ما وصل',
      'internal': false,
      'is_mine': true,
      'from_support': false,
      'created_at': '2026-11-01T10:00:00.000Z',
    },
    {
      'id': 'm-2',
      'body': 'الطرد عند المندوب وبيوصلك اليوم',
      'internal': false,
      'is_mine': false,
      'from_support': true,
      'created_at': '2026-11-01T10:05:00.000Z',
    },
  ],
};

Widget _app(Widget home, {List<Override> overrides = const []}) =>
    ProviderScope(
      overrides: overrides,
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
        home: home,
      ),
    );

void main() {
  group('support — the wire', () {
    test('a conversation decodes with whose message is whose', () {
      final detail = supportTicketDetailFromJson(_ticketWire());

      expect(detail.ticket.status, SupportTicketStatus.pending);
      expect(detail.ticket.category, SupportCategory.order);
      expect(detail.ticket.messagesCount, 2);
      expect(detail.messages.map((m) => m.isMine), [true, false]);
      expect(detail.messages.last.fromSupport, isTrue);
    });

    test('a malformed ticket costs nothing but its own fields', () {
      final ticket = supportTicketFromJson({'status': 'SOMETHING_NEW'});
      expect(ticket.status, SupportTicketStatus.open);
      expect(ticket.category, SupportCategory.general);
      expect(ticket.messagesCount, 0);
    });

    test('the list puts the latest activity first', () {
      final list = supportTicketsFromJson([
        {'id': 'old', 'created_at': '2026-10-01T00:00:00Z'},
        {'id': 'new', 'created_at': '2026-10-02T00:00:00Z'},
      ]);
      expect(list.map((t) => t.id), ['new', 'old']);
    });

    test('the reply notification opens the conversation', () {
      final path = deepLinkPath(Uri.parse('reem://support/tk-1'));
      expect(path, RoutePaths.supportTicketOf('tk-1'));
    });

    test('an order opens the form about that order', () {
      final uri = Uri.parse(RoutePaths.supportNewAboutOrder('ORD-7'));
      expect(uri.path, RoutePaths.supportNew);
      expect(uri.queryParameters, {'category': 'order', 'order': 'ORD-7'});
    });

    test('a closed conversation takes no replies', () {
      expect(SupportTicketStatus.closed.acceptsReplies, isFalse);
      expect(SupportTicketStatus.pending.acceptsReplies, isTrue);
    });
  });

  group('support — the conversation page', () {
    testWidgets('draws the team\'s answer and sends her reply', (tester) async {
      final api = _FakeSupport(supportTicketDetailFromJson(_ticketWire()));

      await tester.pumpWidget(
        _app(
          const SupportTicketScreen(ticketId: 'tk-1'),
          overrides: [supportDataSourceProvider.overrideWithValue(api)],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('الطرد عند المندوب وبيوصلك اليوم'), findsOneWidget);
      expect(find.text(_ar.supportFromTeam), findsOneWidget);
      expect(find.text(_ar.supportStatusPending), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'شكراً كتير');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      expect(api.replies, [('tk-1', 'شكراً كتير')]);
    });
  });

  group('the inbox opens what the phone would', () {
    NotificationEntity notice({String? link, Map<String, dynamic>? data}) =>
        NotificationEntity(
          id: 'n-1',
          title: 'ردّ عليكِ فريق الدعم',
          body: '',
          type: NotificationEntityType.fromWire('system'),
          isRead: false,
          createdAt: DateTime(2026, 11, 8),
          data: data ?? const {},
          deepLink: link,
        );

    test('the server\'s link wins', () {
      expect(
        notificationDestination(notice(link: 'reem://support/tk-1')),
        RoutePaths.supportTicketOf('tk-1'),
      );
    });

    test('a link back to the inbox falls through to the payload', () {
      expect(
        notificationDestination(
          notice(link: 'reem://notifications', data: {'order_id': 'o-1'}),
        ),
        RoutePaths.orderDetailOf('o-1'),
      );
    });

    test('an older server with no link still routes by payload', () {
      expect(
        notificationDestination(notice(data: {'product_id': 'p-1'})),
        RoutePaths.productDetailsOf('p-1'),
      );
    });
  });

  group('size guide', () {
    test(
      'a chart decodes in the reader\'s language, and nothing is nothing',
      () {
        final chart = SizeChart.tryFromJson({
          'name_ar': 'مقاسات الملابس النسائية',
          'name_en': 'Women clothing sizes',
          'columns': ['المقاس', 'الصدر'],
          'cells': [
            ['S', '84-88'],
          ],
        }, arabic: true);
        expect(chart?.title, 'مقاسات الملابس النسائية');
        expect(chart?.rows, [
          ['S', '84-88'],
        ]);
        expect(SizeChart.tryFromJson(null, arabic: true), isNull);
        expect(
          SizeChart.tryFromJson({'columns': [], 'cells': []}, arabic: true),
          isNull,
        );
      },
    );

    testWidgets('the sheet draws every heading and size', (tester) async {
      const chart = SizeChart(
        title: 'مقاسات الملابس النسائية',
        columns: ['المقاس', 'الصدر', 'الخصر'],
        rows: [
          ['S', '84-88', '66-70'],
          // Short: padded, never breaking the table.
          ['M', '88-92'],
        ],
      );
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showSizeGuide(context, chart),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text(_ar.sizeGuide), findsOneWidget);
      for (final text in ['المقاس', 'الصدر', 'الخصر', 'S', 'M', '66-70']) {
        expect(find.text(text), findsOneWidget);
      }
    });
  });

  group('filters — the query', () {
    test('an untouched listing sends nothing extra', () {
      expect(productFiltersQuery(ProductFilters.none), isEmpty);
    });

    test('each setting travels under the name the server reads', () {
      const filters = ProductFilters(
        sort: ProductSort.priceAsc,
        price: PriceRange(min: 10000, max: 25000),
        minRating: 4,
      );
      expect(productFiltersQuery(filters), {
        'sort': 'price_asc',
        'min_price': 10000,
        'max_price': 25000,
        'rating': 4,
      });
    });

    test('a reorder alone does not count as narrowing', () {
      const sorted = ProductFilters(sort: ProductSort.newest);
      expect(sorted.isActive, isTrue);
      expect(sorted.narrows, isFalse);
      expect(
        const ProductFilters(price: PriceRange(max: 10000)).narrows,
        isTrue,
      );
    });
  });

  group('filters — the row', () {
    testWidgets('a price band can be removed from its chip', (tester) async {
      ProductFilters? changed;
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: ProductFilterBar(
              filters: const ProductFilters(price: PriceRange(max: 10000)),
              onChanged: (next) => changed = next,
            ),
          ),
        ),
      );

      expect(find.text(_ar.filterPriceUpTo('10,000')), findsOneWidget);
      expect(find.text(_ar.filterClear), findsOneWidget);

      await tester.tap(find.text(_ar.filterClear));
      expect(changed, ProductFilters.none);
    });

    testWidgets('the filter sheet applies a rating floor', (tester) async {
      ProductFilters? changed;
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: ProductFilterBar(
              filters: ProductFilters.none,
              onChanged: (next) => changed = next,
            ),
          ),
        ),
      );

      await tester.tap(find.text(_ar.filterTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_ar.filterRatingAtLeast(4)));
      await tester.pump();
      await tester.tap(find.text(_ar.filterApply));
      await tester.pumpAndSettle();

      expect(changed?.minRating, 4);
      expect(changed?.price.isOpen, isTrue);
    });
  });
}

/// Serves one conversation and records her replies.
final class _FakeSupport implements SupportRemoteDataSource {
  _FakeSupport(this._detail);

  final SupportTicketDetail _detail;
  final replies = <(String, String)>[];

  @override
  Future<SupportTicketDetail> ticket(String id) async => _detail;

  @override
  Future<SupportMessage> reply(String id, String body) async {
    replies.add((id, body));
    return SupportMessage(
      id: 'm-3',
      body: body,
      isMine: true,
      fromSupport: false,
      createdAt: DateTime.now(),
    );
  }

  @override
  Future<List<SupportTicket>> tickets() async => [_detail.ticket];

  @override
  Future<SupportTicketDetail> open(SupportTicketDraft draft) =>
      throw UnimplementedError();

  @override
  Future<void> close(String id) => throw UnimplementedError();
}
