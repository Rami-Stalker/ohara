import {
  BadRequestException,
  ForbiddenException,
  Injectable,
  Logger,
  NotFoundException,
} from '@nestjs/common';
import {
  NotificationCategory,
  NotificationChannel,
  NotificationType,
  Prisma,
  ProductAnswerAuthor,
  SellerOrderStatus,
} from '@prisma/client';
import { serializePublicUser } from '../../common/serializers';
import { PrismaService } from '../../prisma/prisma.service';
import { NotificationsService } from '../notifications/notifications.service';
import {
  ANSWER_MAX,
  ANSWER_MIN,
  QUESTIONS_PER_DAY,
  QUESTION_MAX,
  QUESTION_MIN,
  answerAuthorFor,
  cleanText,
  leaksContact,
  rankAnswers,
} from './product-qa';

const QUESTION_INCLUDE = {
  user: true,
  answers: {
    where: { hiddenAt: null },
    include: { user: true },
  },
} satisfies Prisma.ProductQuestionInclude;

type QuestionRecord = Prisma.ProductQuestionGetPayload<{
  include: typeof QUESTION_INCLUDE;
}>;

const CONTACT_REFUSAL = {
  code: 'CONTACT_DETAILS_NOT_ALLOWED',
  message: 'بلا أرقام أو روابط — خلّي البيع داخل أوهارا حتى تبقي محمية.',
};

/**
 * «أسئلة وأجوبة» on a product — public, and answered only by people who know.
 *
 * Anyone signed in may ask. Only a boutique that lists the piece («البائعة»)
 * or a woman who received it («اشترتها») may answer, and the badge says
 * which. A question asked once is answered for every shopper after her,
 * which is what takes the same «هل القماش شفاف؟» out of twenty chats.
 *
 * Phone numbers, messenger handles and links are refused in both: the
 * protections a sale has here end at the edge of the platform.
 */
@Injectable()
export class ProductQuestionsService {
  private readonly logger = new Logger(ProductQuestionsService.name);

  constructor(
    private readonly prisma: PrismaService,
    private readonly notifications: NotificationsService,
  ) {}

  async list(productId: string, viewerId: string | undefined, page = 1, limit = 10) {
    const take = Math.min(Math.max(limit, 1), 30);
    const skip = (Math.max(page, 1) - 1) * take;
    const where = { productId, hiddenAt: null };
    const [rows, total] = await Promise.all([
      this.prisma.productQuestion.findMany({
        where,
        include: QUESTION_INCLUDE,
        // Answered questions first: they are the useful ones.
        orderBy: [{ answersCount: 'desc' }, { createdAt: 'desc' }],
        skip,
        take,
      }),
      this.prisma.productQuestion.count({ where }),
    ]);
    const helpful = viewerId
      ? new Set(
          (
            await this.prisma.productAnswerHelpful.findMany({
              where: {
                userId: viewerId,
                answerId: { in: rows.flatMap((row) => row.answers.map((a) => a.id)) },
              },
              select: { answerId: true },
            })
          ).map((row) => row.answerId),
        )
      : new Set<string>();
    const canAnswer = viewerId ? await this.authorKind(viewerId, productId) : null;
    return {
      total,
      page,
      can_answer: canAnswer !== null,
      questions: rows.map((row) => this.serialize(row, viewerId, helpful)),
    };
  }

  async ask(userId: string, productId: string, text: string) {
    const product = await this.prisma.product.findFirst({
      where: { id: productId, status: 'ACTIVE' },
      select: { id: true, title: true },
    });
    if (!product) throw new NotFoundException('Product not found');
    const clean = cleanText(text, QUESTION_MIN, QUESTION_MAX);
    if (!clean) {
      throw new BadRequestException(
        `A question is ${QUESTION_MIN}–${QUESTION_MAX} characters`,
      );
    }
    if (leaksContact(clean)) throw new BadRequestException(CONTACT_REFUSAL);
    const today = await this.prisma.productQuestion.count({
      where: { userId, createdAt: { gt: new Date(Date.now() - 86_400_000) } },
    });
    if (today >= QUESTIONS_PER_DAY) {
      throw new BadRequestException({
        code: 'TOO_MANY_QUESTIONS',
        message: 'سألتِ كتير اليوم — كمّلي بكرا.',
      });
    }

    const question = await this.prisma.productQuestion.create({
      data: { productId, userId, text: clean },
      include: QUESTION_INCLUDE,
    });

    // Every boutique that lists it is asked; the first to answer helps all.
    const sellers = await this.prisma.sellerOffer.findMany({
      where: { productId, status: 'ACTIVE' },
      select: { sellerId: true },
      distinct: ['sellerId'],
    });
    for (const { sellerId } of sellers) {
      if (sellerId === userId) continue;
      await this.notify(sellerId, productId, {
        title: 'سؤال جديد عن قطعة عندكِ',
        body: `«${product.title}»: ${clean}`,
      });
    }
    return this.serialize(question, userId, new Set());
  }

  async answer(userId: string, questionId: string, text: string) {
    const question = await this.prisma.productQuestion.findFirst({
      where: { id: questionId, hiddenAt: null },
      include: { product: { select: { id: true, title: true } } },
    });
    if (!question) throw new NotFoundException('Question not found');
    const kind = await this.authorKind(userId, question.productId);
    if (!kind) {
      throw new ForbiddenException({
        code: 'NOT_ALLOWED_TO_ANSWER',
        message: 'بيجاوب على الأسئلة البائعة أو اللي اشترت القطعة.',
      });
    }
    const clean = cleanText(text, ANSWER_MIN, ANSWER_MAX);
    if (!clean) {
      throw new BadRequestException(`An answer is ${ANSWER_MIN}–${ANSWER_MAX} characters`);
    }
    if (leaksContact(clean)) throw new BadRequestException(CONTACT_REFUSAL);

    await this.prisma.$transaction([
      this.prisma.productAnswer.create({
        data: {
          questionId,
          userId,
          text: clean,
          authorKind: kind as ProductAnswerAuthor,
        },
      }),
      this.prisma.productQuestion.update({
        where: { id: questionId },
        data: { answersCount: { increment: 1 } },
      }),
    ]);

    if (question.userId !== userId) {
      await this.notify(question.userId, question.productId, {
        title: kind === 'SELLER' ? 'البائعة جاوبت سؤالكِ' : 'وحدة اشترتها جاوبت سؤالكِ',
        body: `«${question.product.title}»: ${clean}`,
      });
    }
    const updated = await this.prisma.productQuestion.findUniqueOrThrow({
      where: { id: questionId },
      include: QUESTION_INCLUDE,
    });
    return this.serialize(updated, userId, new Set());
  }

  /** «مفيد» — one mark per woman per answer; toggles. */
  async toggleHelpful(userId: string, answerId: string) {
    const answer = await this.prisma.productAnswer.findFirst({
      where: { id: answerId, hiddenAt: null },
      select: { id: true, userId: true },
    });
    if (!answer) throw new NotFoundException('Answer not found');
    if (answer.userId === userId) {
      throw new BadRequestException('Your own answer cannot be marked helpful');
    }
    const key = { answerId_userId: { answerId, userId } };
    const existing = await this.prisma.productAnswerHelpful.findUnique({ where: key });
    await this.prisma.$transaction(
      existing
        ? [
            this.prisma.productAnswerHelpful.delete({ where: key }),
            this.prisma.productAnswer.update({
              where: { id: answerId },
              data: { helpfulCount: { decrement: 1 } },
            }),
          ]
        : [
            this.prisma.productAnswerHelpful.create({ data: { answerId, userId } }),
            this.prisma.productAnswer.update({
              where: { id: answerId },
              data: { helpfulCount: { increment: 1 } },
            }),
          ],
    );
    return { answer_id: answerId, helpful: !existing };
  }

  /** Her own question, withdrawn. */
  async remove(userId: string, questionId: string) {
    const removed = await this.prisma.productQuestion.updateMany({
      where: { id: questionId, userId, hiddenAt: null },
      data: { hiddenAt: new Date() },
    });
    if (removed.count === 0) throw new NotFoundException('Question not found');
    return { id: questionId, removed: true };
  }

  /** Moderation: hide a question or an answer from every reader. */
  async hide(target: 'question' | 'answer', id: string) {
    const now = new Date();
    if (target === 'question') {
      const hidden = await this.prisma.productQuestion.updateMany({
        where: { id, hiddenAt: null },
        data: { hiddenAt: now },
      });
      if (hidden.count === 0) throw new NotFoundException('Question not found');
    } else {
      const answer = await this.prisma.productAnswer.findFirst({
        where: { id, hiddenAt: null },
        select: { questionId: true },
      });
      if (!answer) throw new NotFoundException('Answer not found');
      await this.prisma.$transaction([
        this.prisma.productAnswer.update({ where: { id }, data: { hiddenAt: now } }),
        this.prisma.productQuestion.update({
          where: { id: answer.questionId },
          data: { answersCount: { decrement: 1 } },
        }),
      ]);
    }
    return { id, hidden: true };
  }

  /** Whether, and as whom, she may answer questions on this product. */
  private async authorKind(userId: string, productId: string) {
    const [sells, bought] = await Promise.all([
      this.prisma.sellerOffer.count({
        where: { productId, sellerId: userId, status: { not: 'ARCHIVED' } },
      }),
      this.prisma.orderItem.count({
        where: {
          productId,
          sellerOrder: {
            status: { in: [SellerOrderStatus.DELIVERED, SellerOrderStatus.EXCHANGED] },
            order: { userId },
          },
        },
      }),
    ]);
    return answerAuthorFor({ sellsIt: sells > 0, boughtIt: bought > 0 });
  }

  private serialize(row: QuestionRecord, viewerId: string | undefined, helpful: Set<string>) {
    return {
      id: row.id,
      text: row.text,
      created_at: row.createdAt.toISOString(),
      user: serializePublicUser(row.user),
      is_mine: row.userId === viewerId,
      answers: rankAnswers(row.answers).map((answer) => ({
        id: answer.id,
        text: answer.text,
        author_kind: answer.authorKind.toLowerCase(),
        user: serializePublicUser(answer.user),
        helpful_count: answer.helpfulCount,
        marked_helpful: helpful.has(answer.id),
        created_at: answer.createdAt.toISOString(),
      })),
    };
  }

  private async notify(
    userId: string,
    productId: string,
    message: { title: string; body: string },
  ): Promise<void> {
    try {
      await this.notifications.dispatch(userId, {
        user_ids: [userId],
        channels: [NotificationChannel.IN_APP, NotificationChannel.PUSH],
        type: NotificationType.system,
        title: message.title,
        body: message.body.length > 140 ? `${message.body.slice(0, 139)}…` : message.body,
        payload: {
          product_id: productId,
          deepLink: `reem://product-details?id=${productId}`,
        },
        category: NotificationCategory.TRANSACTIONAL,
      });
    } catch (error) {
      this.logger.warn(`Q&A notice failed: ${(error as Error).message}`);
    }
  }
}
