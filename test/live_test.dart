// «بث مباشر» on the phone: the wire format, the feed, and the stream screen
// in each state — without a video provider, which the tests never need.
//
//   flutter test test/live_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/features/live/data/live_remote_datasource.dart';
import 'package:ohara/features/live/presentation/live_providers.dart';
import 'package:ohara/features/live/presentation/screens/live_feed_screen.dart';
import 'package:ohara/features/live/presentation/screens/live_stream_screen.dart';
import 'package:ohara/features/live/presentation/video/live_video_session.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

Map<String, dynamic> _stream({
  String id = 's1',
  String status = 'scheduled',
  bool mine = false,
  bool reminded = false,
  bool video = true,
  bool offer = true,
}) => {
  'id': id,
  'title': 'تشكيلة الشتاء',
  'cover_url': null,
  'status': status,
  'scheduled_at': DateTime.now()
      .add(const Duration(hours: 2))
      .toUtc()
      .toIso8601String(),
  'started_at': null,
  'seller': {'id': 'u9', 'name': 'بوتيك ريم', 'image_url': null},
  'is_mine': mine,
  'reminded': reminded,
  'reminders_count': 4,
  'video_available': video,
  'live_offer': offer
      ? {'code': 'LIVEAB12', 'discount_percent': 15, 'active': status == 'live'}
      : null,
  'products': [
    {
      'offer_id': 'o1',
      'pinned': false,
      'price': {'amount': '200000', 'currency': 'SYP'},
      'in_stock': true,
      'product': {'id': 'p1', 'title': 'فستان أحمر', 'image': null},
    },
    {
      'offer_id': 'o2',
      'pinned': true,
      'price': {'amount': '50000', 'currency': 'SYP'},
      'in_stock': false,
      'product': {'id': 'p2', 'title': 'شال صوف', 'image': null},
    },
  ],
};

class _FakeLive implements LiveRemoteDataSource {
  _FakeLive(this.stream);

  Map<String, dynamic> stream;
  int watched = 0;

  @override
  Future<LiveStream> detail(String id) async => LiveStream.fromJson(stream)!;

  @override
  Future<LiveJoin> watch(String id) async {
    watched += 1;
    // A provider this build does not know: the screen must carry on without video.
    return const LiveJoin(
      provider: 'none',
      url: '',
      token: '',
      canPublish: false,
    );
  }

  @override
  Future<List<LiveComment>> comments(String id, {DateTime? after}) async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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

Future<void> _pumpStream(WidgetTester tester, _FakeLive api) async {
  await tester.pumpWidget(
    _app(
      const LiveStreamScreen(streamId: 's1'),
      overrides: [liveDataSourceProvider.overrideWithValue(api)],
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  test('a stream reads its status, offer and the pinned piece first', () {
    final stream = LiveStream.fromJson(_stream(status: 'live'))!;
    expect(stream.isLive, isTrue);
    expect(stream.liveOffer?.code, 'LIVEAB12');
    expect(stream.liveOffer?.active, isTrue);
    expect(stream.pinned?.offerId, 'o2');
    expect(stream.pinned?.inStock, isFalse);
    expect(stream.products.first.price.approximateValue, 200000);
    expect(LiveStream.fromJson(const {'title': 'x'}), isNull);
    expect(LiveStatus.fromWire('cancelled'), LiveStatus.cancelled);
  });

  test('an unknown video provider gives no session rather than a crash', () {
    expect(createLiveVideoSession('none'), isNull);
    expect(createLiveVideoSession('somebody-else'), isNull);
  });

  testWidgets('the feed puts what is live before what is coming', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const LiveFeedScreen(),
        overrides: [
          liveFeedProvider.overrideWith(
            (ref) async => [
              LiveStream.fromJson(_stream(id: 'a', status: 'live'))!,
              LiveStream.fromJson(_stream(id: 'b', offer: false))!,
            ],
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final live = tester.getTopLeft(find.text('مباشر هلّق')).dy;
    final soon = tester.getTopLeft(find.text('قريباً')).dy;
    expect(live, lessThan(soon));
    expect(find.text('خصم 15٪ خلال البث'), findsOneWidget);
    expect(find.byTooltip('ذكّريني'), findsOneWidget);
  });

  testWidgets(
    'a shopper before the stream sees when, the pieces and «ذكّريني»',
    (tester) async {
      final api = _FakeLive(_stream());
      await _pumpStream(tester, api);
      expect(find.text('ذكّريني'), findsOneWidget);
      expect(find.textContaining('بيبدأ'), findsOneWidget);
      // The code is not shown to her before the stream is on.
      expect(find.textContaining('LIVEAB12'), findsNothing);
      expect(api.watched, 0);
    },
  );

  testWidgets(
    'on air, she gets the code, the pinned piece and a comment button',
    (tester) async {
      final api = _FakeLive(_stream(status: 'live'));
      await _pumpStream(tester, api);
      expect(api.watched, 1);
      expect(find.text('خصم 15٪ · LIVEAB12'), findsOneWidget);
      expect(find.text('شال صوف'), findsOneWidget);
      expect(find.text('خلصت الكمية'), findsOneWidget);
      expect(find.text('اكتبي تعليق…'), findsOneWidget);
    },
  );

  testWidgets('the boutique cannot go live until video is configured', (
    tester,
  ) async {
    final api = _FakeLive(_stream(mine: true, video: false));
    await _pumpStream(tester, api);
    final button = tester.widget<PrimaryButton>(
      find.widgetWithText(PrimaryButton, 'ابدئي البث'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('after the stream, the pieces stay shoppable', (tester) async {
    final api = _FakeLive(_stream(status: 'ended'));
    await _pumpStream(tester, api);
    expect(find.text('انتهى البث. القطع لسا موجودة.'), findsOneWidget);
    expect(find.text('القطع (2)'), findsOneWidget);
    expect(find.textContaining('LIVEAB12'), findsNothing);
  });
}
