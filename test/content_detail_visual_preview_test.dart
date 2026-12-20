// Renders a post's own page to PNGs — the activity view its author opens from
// «إعجاب جديد» / «تعليق جديد», and the post as somebody else opens it — and
// checks each says the right thing.
//
//   flutter test test/content_detail_visual_preview_test.dart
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
import 'package:ohara/core/result/result.dart';
import 'package:ohara/core/shared/entities/media.dart';
import 'package:ohara/core/shared/entities/user.dart';
import 'package:ohara/features/auth/presentation/providers/auth_notifier.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/auth/presentation/providers/auth_state.dart';
import 'package:ohara/features/social/domain/entities/content.dart';
import 'package:ohara/features/social/domain/entities/content_audience.dart';
import 'package:ohara/features/social/domain/entities/content_comment.dart';
import 'package:ohara/features/social/domain/repositories/social_repository.dart';
import 'package:ohara/features/social/presentation/providers/social_providers.dart';
import 'package:ohara/features/social/presentation/screens/content_detail_screen.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

final _captureKey = GlobalKey();

Future<void> _loadFonts() async {
  for (final entry in const {
    'Cairo': 'assets/fonts/Cairo-VariableFont.ttf',
    'PlayfairDisplay': 'assets/fonts/PlayfairDisplay-VariableFont.ttf',
  }.entries) {
    final loader = FontLoader(entry.key)
      ..addFont(
        File(entry.value).readAsBytes().then((b) => ByteData.view(b.buffer)),
      );
    await loader.load();
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final boundary =
        _captureKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ImageByteFormat.png);
    final dir = Directory('build/visual')..createSync(recursive: true);
    final file = File('${dir.path}/$name.png')
      ..writeAsBytesSync(data!.buffer.asUint8List());
    // ignore: avoid_print
    print('wrote ${file.path}');
  });
}

Future<void> _pump(
  WidgetTester tester, {
  required User me,
  required ThemeMode mode,
  ContentDetailFocus focus = ContentDetailFocus.none,
  String? commentId,
  List<ContentComment> comments = const [],
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authNotifierProvider.overrideWith((ref) => _SignedIn(me)),
        socialRepositoryProvider.overrideWithValue(_Social(comments)),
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
        home: RepaintBoundary(
          key: _captureKey,
          child: ContentDetailScreen(
            contentId: _post.id,
            focus: focus,
            commentId: commentId,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(_loadFonts);

  setUp(() {});

  testWidgets('her own post opens on its activity, not as the feed draws it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      await _pump(
        tester,
        me: _seller,
        mode: mode,
        focus: ContentDetailFocus.comments,
        commentId: 'c2',
        comments: _comments,
      );

      expect(find.text('نشاط منشوركِ'), findsOneWidget);
      // Not the community feed's heading, and no «be the first» on her own.
      expect(find.text('المجتمع'), findsNothing);
      expect(find.text('خليكِ أول وحدة بتقول رأيها.'), findsNothing);
      expect(find.text('سعره كم؟ وفي مقاس M؟'), findsOneWidget);
      expect(find.text('اكتبي تعليق أو ردّي على متابِعاتكِ…'), findsOneWidget);

      await _capture(tester, 'content_activity_comments_${mode.name}');
    }
  });

  testWidgets('a like opens on who reacted', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await _pump(
      tester,
      me: _seller,
      mode: ThemeMode.light,
      focus: ContentDetailFocus.likes,
    );

    expect(find.text('نشاط منشوركِ'), findsOneWidget);
    expect(find.text('ليلى'), findsOneWidget);
    expect(find.text('مها'), findsOneWidget);
    // No reply box on the reactions tab.
    expect(find.text('اكتبي تعليق أو ردّي على متابِعاتكِ…'), findsNothing);

    await _capture(tester, 'content_activity_reactions_light');
  });

  testWidgets('her own post with no comments says so, plainly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await _pump(tester, me: _seller, mode: ThemeMode.light);

    expect(find.text('ما في تعليقات لهلّق'), findsOneWidget);
    expect(find.text('خليكِ أول وحدة بتقول رأيها.'), findsNothing);

    await _capture(tester, 'content_activity_empty_light');
  });

  testWidgets('somebody else opens the post with the thread beneath it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await _pump(
      tester,
      me: _shopper,
      mode: ThemeMode.light,
      comments: _comments,
    );

    expect(find.text('منشور'), findsOneWidget);
    expect(find.text('المجتمع'), findsNothing);
    expect(find.text('نشاط منشوركِ'), findsNothing);
    expect(find.text('سعره كم؟ وفي مقاس M؟'), findsOneWidget);

    await _capture(tester, 'content_viewer_light');
  });
}

final _seller = User(
  id: 's-atelier',
  name: 'أتيليه رهف',
  username: 'rahaf_atelier',
  phone: '',
  role: UserRole.seller,
  isVerified: true,
  createdAt: DateTime(2026, 1, 1),
);

final _shopper = User(
  id: 'u-maha',
  name: 'مها',
  username: 'maha',
  phone: '',
  createdAt: DateTime(2026, 1, 1),
);

final _laila = User(
  id: 'u-laila',
  name: 'ليلى',
  username: 'laila',
  phone: '',
  createdAt: DateTime(2026, 1, 1),
);

final _post = Content(
  id: 'p1',
  author: _seller,
  authorKind: ContentAuthorKind.seller,
  format: ContentFormat.post,
  status: ContentStatus.published,
  moderationState: ContentModerationState.active,
  visibility: ContentVisibility.public,
  createdAt: DateTime.now().subtract(const Duration(hours: 5)),
  body: 'فستان سهرة من تشكيلة الشتاء — قماش مخمل ناعم وتطريز يدوي ✨',
  media: const [MediaItem(url: '')],
  counts: const ContentCounts(likes: 12, comments: 2, saves: 4, shares: 1),
);

final _comments = [
  ContentComment(
    id: 'c1',
    user: _laila,
    body: 'روعة! بيجي بلون كحلي؟',
    createdAt: DateTime.now().subtract(const Duration(hours: 3)),
  ),
  ContentComment(
    id: 'c2',
    user: _shopper,
    body: 'سعره كم؟ وفي مقاس M؟',
    createdAt: DateTime.now().subtract(const Duration(minutes: 20)),
  ),
];

/// Signed in, without the session machinery behind it.
class _SignedIn extends StateNotifier<AuthState> implements AuthNotifier {
  _SignedIn(User user) : super(AuthState(user: user, isInitialized: true));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Social implements SocialRepository {
  _Social(this._comments);

  final List<ContentComment> _comments;

  @override
  Future<Result<Content>> byId(String contentId) async => Success(_post);

  @override
  Future<Result<PaginatedData<ContentComment>>> comments(
    String contentId, {
    int page = 1,
    int limit = 20,
  }) async => Success(
    PaginatedData(items: _comments, pageInfo: PageInfo.empty),
  );

  @override
  Future<Result<ContentAudience>> audience(String contentId) async => Success(
    ContentAudience(
      contentId: contentId,
      reactions: 12,
      reactionBreakdown: const {'❤️': 9, '😍': 3},
      reactors: [
        ContentReactor(
          user: _laila,
          reaction: '😍',
          reactedAt: DateTime.now().subtract(const Duration(minutes: 8)),
        ),
        ContentReactor(
          user: _shopper,
          reactedAt: DateTime.now().subtract(const Duration(hours: 2)),
        ),
      ],
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
