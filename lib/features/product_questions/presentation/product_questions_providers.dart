import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/product_questions/data/product_questions_remote_datasource.dart';

final productQuestionsDataSourceProvider =
    Provider<ProductQuestionsRemoteDataSource>(
      (ref) => ProductQuestionsRemoteDataSourceImpl(ref.watch(dioProvider)),
    );

/// Keyed by product and how many to load: three on the product page, thirty
/// on the full list.
final productQuestionsProvider = FutureProvider.autoDispose
    .family<QuestionsPage, (String, int)>((ref, key) async {
      ref.watch(authNotifierProvider.select((s) => s.user?.id));
      final (productId, limit) = key;
      try {
        return await ref
            .watch(productQuestionsDataSourceProvider)
            .list(productId, limit: limit);
      } catch (_) {
        return const QuestionsPage();
      }
    });

class ProductQuestionActions {
  ProductQuestionActions(this._ref);

  final Ref _ref;

  ProductQuestionsRemoteDataSource get _api =>
      _ref.read(productQuestionsDataSourceProvider);

  Future<void> ask(String productId, String text) async {
    await _api.ask(productId, text);
    _ref.invalidate(productQuestionsProvider);
  }

  Future<void> answer(String questionId, String text) async {
    await _api.answer(questionId, text);
    _ref.invalidate(productQuestionsProvider);
  }

  Future<void> toggleHelpful(String answerId) async {
    await _api.toggleHelpful(answerId);
    _ref.invalidate(productQuestionsProvider);
  }
}

final productQuestionActionsProvider = Provider<ProductQuestionActions>(
  ProductQuestionActions.new,
);
