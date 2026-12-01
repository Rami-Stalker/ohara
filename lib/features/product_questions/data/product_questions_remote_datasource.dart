import 'package:equatable/equatable.dart';
import 'package:ohara/core/network/api_endpoints.dart';
import 'package:ohara/core/network/base_remote_datasource.dart';
import 'package:ohara/core/shared/entities/user.dart';
import 'package:ohara/core/shared/models/user_model.dart';

class ProductAnswer extends Equatable {
  const ProductAnswer({
    required this.id,
    required this.text,
    required this.bySeller,
    required this.user,
    required this.helpfulCount,
    required this.markedHelpful,
  });

  final String id;
  final String text;

  /// «البائعة» when true, «اشترتها» otherwise.
  final bool bySeller;
  final User user;
  final int helpfulCount;
  final bool markedHelpful;

  @override
  List<Object?> get props => [id, helpfulCount, markedHelpful];
}

class ProductQuestion extends Equatable {
  const ProductQuestion({
    required this.id,
    required this.text,
    required this.user,
    required this.isMine,
    required this.answers,
    required this.createdAt,
  });

  final String id;
  final String text;
  final User user;
  final bool isMine;
  final List<ProductAnswer> answers;
  final DateTime createdAt;

  @override
  List<Object?> get props => [id, answers];
}

class QuestionsPage extends Equatable {
  const QuestionsPage({
    this.questions = const [],
    this.total = 0,
    this.canAnswer = false,
  });

  final List<ProductQuestion> questions;
  final int total;

  /// She sells it or received it, so she may answer.
  final bool canAnswer;

  @override
  List<Object?> get props => [questions, total, canAnswer];
}

ProductQuestion? productQuestionFromJson(Map<String, dynamic> json) {
  final id = json['id'] as String?;
  final user = json['user'];
  if (id == null || user is! Map<String, dynamic>) return null;
  return ProductQuestion(
    id: id,
    text: json['text'] as String? ?? '',
    user: UserModel.fromJson(user),
    isMine: json['is_mine'] == true,
    createdAt:
        DateTime.tryParse(json['created_at'] as String? ?? '')?.toLocal() ??
        DateTime.now(),
    answers: [
      for (final row in (json['answers'] as List?) ?? const [])
        if (row is Map<String, dynamic> && row['user'] is Map<String, dynamic>)
          ProductAnswer(
            id: row['id'] as String? ?? '',
            text: row['text'] as String? ?? '',
            bySeller: row['author_kind'] == 'seller',
            user: UserModel.fromJson(row['user'] as Map<String, dynamic>),
            helpfulCount: (row['helpful_count'] as num?)?.toInt() ?? 0,
            markedHelpful: row['marked_helpful'] == true,
          ),
    ],
  );
}

QuestionsPage questionsPageFromJson(Map<String, dynamic> json) => QuestionsPage(
  total: (json['total'] as num?)?.toInt() ?? 0,
  canAnswer: json['can_answer'] == true,
  questions: [
    for (final row in (json['questions'] as List?) ?? const [])
      if (row is Map<String, dynamic>) ?productQuestionFromJson(row),
  ],
);

abstract interface class ProductQuestionsRemoteDataSource {
  Future<QuestionsPage> list(String productId, {int limit});

  Future<void> ask(String productId, String text);

  Future<void> answer(String questionId, String text);

  Future<void> toggleHelpful(String answerId);
}

final class ProductQuestionsRemoteDataSourceImpl extends BaseRemoteDataSource
    implements ProductQuestionsRemoteDataSource {
  const ProductQuestionsRemoteDataSourceImpl(super.dio);

  @override
  Future<QuestionsPage> list(String productId, {int limit = 3}) async =>
      questionsPageFromJson(
        await getJson(
          ApiEndpoints.productQuestions(productId),
          query: {'limit': limit},
        ),
      );

  @override
  Future<void> ask(String productId, String text) async {
    await postJson(
      ApiEndpoints.productQuestions(productId),
      body: {'text': text},
    );
  }

  @override
  Future<void> answer(String questionId, String text) async {
    await postJson(
      ApiEndpoints.questionAnswers(questionId),
      body: {'text': text},
    );
  }

  @override
  Future<void> toggleHelpful(String answerId) async {
    await postJson(ApiEndpoints.answerHelpful(answerId));
  }
}
