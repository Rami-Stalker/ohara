// «أسئلة وأجوبة» on the phone.
//
//   flutter test test/product_questions_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/features/product_questions/data/product_questions_remote_datasource.dart';
import 'package:ohara/features/product_questions/presentation/product_questions_providers.dart';
import 'package:ohara/features/product_questions/presentation/product_questions_section.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

Map<String, dynamic> _user(String name) => {
  'id': 'u-$name',
  'name': name,
  'username': name,
  'created_at': '2026-01-01T00:00:00Z',
};

final _wire = <String, dynamic>{
  'total': 5,
  'page': 1,
  'can_answer': true,
  'questions': [
    {
      'id': 'q1',
      'text': 'هل القماش شفاف؟',
      'created_at': '2026-11-26T10:00:00Z',
      'user': _user('لينا'),
      'is_mine': false,
      'answers': [
        {
          'id': 'a1',
          'text': 'لا، مبطّن بالكامل',
          'author_kind': 'seller',
          'user': _user('بوتيك'),
          'helpful_count': 4,
          'marked_helpful': true,
        },
        {
          'id': 'a2',
          'text': 'أكيد مو شفاف',
          'author_kind': 'buyer',
          'user': _user('سارة'),
          'helpful_count': 1,
          'marked_helpful': false,
        },
      ],
    },
    {
      'id': 'q2',
      'text': 'هل المقاس مضبوط؟',
      'created_at': '2026-11-26T11:00:00Z',
      'user': _user('ريم'),
      'is_mine': true,
      'answers': <dynamic>[],
    },
  ],
};

Widget _host(QuestionsPage page) => ProviderScope(
  overrides: [productQuestionsProvider.overrideWith((ref, key) async => page)],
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
    home: const Scaffold(
      body: SingleChildScrollView(
        child: ProductQuestionsSection(productId: 'p1'),
      ),
    ),
  ),
);

void main() {
  test('a page reads questions, answers and who may answer', () {
    final page = questionsPageFromJson(_wire);
    expect(page.total, 5);
    expect(page.canAnswer, isTrue);
    expect(page.questions, hasLength(2));
    expect(page.questions.first.answers.first.bySeller, isTrue);
    expect(page.questions.first.answers.first.markedHelpful, isTrue);
    expect(page.questions.last.isMine, isTrue);
  });

  testWidgets('the section shows answers with their badges and the way to more',
      (tester) async {
    await tester.pumpWidget(_host(questionsPageFromJson(_wire)));
    await tester.pumpAndSettle();
    expect(find.text('أسئلة وأجوبة (5)'), findsOneWidget);
    expect(find.text('س: هل القماش شفاف؟'), findsOneWidget);
    expect(find.text('البائعة'), findsOneWidget);
    expect(find.text('اشترتها'), findsOneWidget);
    expect(find.text('مفيد (4)'), findsOneWidget);
    expect(find.text('بانتظار جواب'), findsOneWidget);
    // She may answer the other woman's question, not her own.
    expect(find.text('جاوبي'), findsOneWidget);
    expect(find.text('كل الأسئلة (5)'), findsOneWidget);
  });

  testWidgets('no questions yet invites the first one', (tester) async {
    await tester.pumpWidget(_host(const QuestionsPage()));
    await tester.pumpAndSettle();
    expect(find.textContaining('كوني أول وحدة'), findsOneWidget);
    expect(find.text('اسألي عن القطعة'), findsOneWidget);
  });
}
