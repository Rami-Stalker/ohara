// «المقرّبات» and story stickers on the phone: reading them off the wire,
// what a viewer sees before and after voting, and what the composer sends.
//
//   flutter test test/story_stickers_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/core/shared/entities/story_sticker.dart';
import 'package:ohara/core/shared/models/story_model.dart';
import 'package:ohara/features/stories/data/models/sticker_results_model.dart';
import 'package:ohara/features/stories/presentation/widgets/story_sticker_views.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

final _storyWire = <String, dynamic>{
  'id': 's1',
  'user': {
    'id': 'u1',
    'name': 'ريم',
    'username': 'reem',
    'created_at': '2026-01-01T00:00:00.000Z',
  },
  'media': {'url': 'https://cdn/x.jpg', 'type': 'image'},
  'expires_at': '2026-11-27T10:00:00.000Z',
  'created_at': '2026-11-26T10:00:00.000Z',
  'audience': 'close_friends',
  'stickers': [
    {
      'id': 'p1',
      'kind': 'poll',
      'x': 0.5,
      'y': 0.6,
      'question': 'أي لون أحلى؟',
      'options': ['الأسود', 'الخمري'],
      'my_vote': null,
      'total_votes': null,
      'results': null,
    },
    {
      'id': 'q1',
      'kind': 'question',
      'x': 0.5,
      'y': 0.75,
      'prompt': 'اسأليني',
      'answered': false,
      'answers_count': null,
    },
    {
      'id': 'c1',
      'kind': 'countdown',
      'x': 0.5,
      'y': 0.9,
      'title': 'الإطلاق',
      'ends_at': '2030-01-01T00:00:00.000Z',
      'reminded': false,
      'reminders_count': null,
    },
    {'id': 'zzz', 'kind': 'hologram'},
  ],
};

Widget _host(Widget child) => MaterialApp(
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
  home: Scaffold(
    backgroundColor: Colors.black,
    body: Center(child: SizedBox(width: 300, child: child)),
  ),
);

void main() {
  group('reading the wire', () {
    test('a close-friends story carries its stickers; unknown kinds are skipped', () {
      final story = StoryModel.fromJson(_storyWire);
      expect(story.isCloseFriends, isTrue);
      expect(story.stickers, hasLength(3));
      expect(story.stickers[0], isA<PollSticker>());
      expect(story.stickers[1], isA<QuestionSticker>());
      expect(story.stickers[2], isA<CountdownSticker>());
      expect((story.stickers[0] as PollSticker).revealed, isFalse);
    });

    test('an older story without the new keys still reads', () {
      final story = StoryModel.fromJson({
        ..._storyWire,
        'audience': null,
        'stickers': null,
      });
      expect(story.isCloseFriends, isFalse);
      expect(story.stickers, isEmpty);
    });

    test('author results read tallies, voters and questions', () {
      final user = _storyWire['user'];
      final poll = stickerResultsFromJson({
        'id': 'p1',
        'kind': 'poll',
        'question': 'أي لون؟',
        'options': ['أ', 'ب'],
        'total_votes': 3,
        'results': [67, 33],
        'voters': [
          {'user': user, 'option_index': 1},
        ],
      })!;
      expect(poll.title, 'أي لون؟');
      expect(poll.percentages, [67, 33]);
      expect(poll.voters.single.optionIndex, 1);
      final question = stickerResultsFromJson({
        'id': 'q1',
        'kind': 'question',
        'prompt': 'اسأليني',
        'answers': [
          {'user': user, 'text': 'شو المقاس؟', 'created_at': '2026-11-26T11:00:00Z'},
        ],
      })!;
      expect(question.answers.single.text, 'شو المقاس؟');
    });
  });

  group('the composer', () {
    test('drafts serialise the shape the server validates', () {
      final poll = const PollStickerDraft(
        question: ' أي لون؟ ',
        options: [' أسود', 'خمري '],
        y: 0.7,
      ).toJson();
      expect(poll, {
        'kind': 'poll',
        'question': 'أي لون؟',
        'options': ['أسود', 'خمري'],
        'x': 0.5,
        'y': 0.7,
      });
      final countdown = CountdownStickerDraft(
        title: 'الإطلاق',
        endsAt: DateTime.utc(2026, 12, 1, 18),
      ).toJson();
      expect(countdown['ends_at'], '2026-12-01T18:00:00.000Z');
    });
  });

  group('a viewer', () {
    testWidgets('sees no tally before voting, and the tally after', (
      tester,
    ) async {
      var sticker = const PollSticker(
        id: 'p1',
        x: 0.5,
        y: 0.5,
        question: 'أي لون أحلى؟',
        options: ['الأسود', 'الخمري'],
      );
      int? voted;
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) => PollStickerView(
              sticker: sticker,
              interactive: true,
              onVote: (index) async {
                voted = index;
                final updated = PollSticker(
                  id: 'p1',
                  x: 0.5,
                  y: 0.5,
                  question: sticker.question,
                  options: sticker.options,
                  myVote: index,
                  totalVotes: 3,
                  results: const [33, 67],
                );
                setState(() => sticker = updated);
                return updated;
              },
            ),
          ),
        ),
      );
      expect(find.textContaining('%'), findsNothing);
      await tester.tap(find.text('الخمري'));
      await tester.pumpAndSettle();
      expect(voted, 1);
      expect(find.text('67%'), findsOneWidget);
      expect(find.text('33%'), findsOneWidget);
    });

    testWidgets('can ask to be reminded of a countdown', (tester) async {
      bool? asked;
      await tester.pumpWidget(
        _host(
          CountdownStickerView(
            sticker: CountdownSticker(
              id: 'c1',
              x: 0.5,
              y: 0.5,
              title: 'الإطلاق',
              endsAt: DateTime.now().add(const Duration(days: 2, hours: 3)),
            ),
            interactive: true,
            onRemind: (remind) async {
              asked = remind;
              return null;
            },
          ),
        ),
      );
      expect(find.text('الإطلاق'), findsOneWidget);
      expect(find.textContaining('2 يوم'), findsOneWidget);
      await tester.tap(find.text('ذكّريني'));
      await tester.pump();
      expect(asked, isTrue);
      // The ticking clock is a periodic timer; end it before the test does.
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the author sees counts instead of controls', (tester) async {
      await tester.pumpWidget(
        _host(
          Column(
            children: [
              QuestionStickerView(
                sticker: const QuestionSticker(
                  id: 'q1',
                  x: 0.5,
                  y: 0.5,
                  prompt: 'اسأليني',
                  answersCount: 4,
                ),
                interactive: false,
                onAsk: (_) async => null,
                onHold: () {},
                onRelease: () {},
              ),
              const CloseFriendsBadge(),
            ],
          ),
        ),
      );
      expect(find.text('4 أسئلة'), findsOneWidget);
      expect(find.text('المقرّبات'), findsOneWidget);
    });
  });
}
