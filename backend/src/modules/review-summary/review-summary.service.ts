import { Injectable, Logger } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { Prisma, ReviewStatus } from '@prisma/client';
import { PrismaService } from '../../prisma/prisma.service';
import {
  ASPECT_AR,
  MIN_REVIEWS_FOR_SUMMARY,
  ReviewDigest,
  digest,
  templateSummary,
} from './review-digest';
import { ReviewPhraser, ReviewPhraserConfig } from './review-phraser';

/** How many anonymous excerpts the model sees — enough to sound real. */
const EXCERPTS = 20;

/**
 * «ملخص المراجعات» — the reviews in three sentences, at the top of them.
 *
 * Read-through cache: a product's summary is recomputed (by rules, which is
 * fast) whenever its approved-review count has changed since it was written.
 * The nightly sweep then asks the model to rephrase the ones still in the
 * rules' words, if a model is configured. The figures never change between
 * the two: the model is handed them and may not add any.
 */
@Injectable()
export class ReviewSummaryService {
  private readonly logger = new Logger(ReviewSummaryService.name);
  private readonly phraser: ReviewPhraser;

  constructor(
    private readonly prisma: PrismaService,
    config: ConfigService,
  ) {
    this.phraser = new ReviewPhraser(
      config.get<ReviewPhraserConfig>('reviewSummary') ?? {
        provider: 'none',
        apiKey: '',
        baseUrl: '',
        model: '',
        timeoutMs: 0,
      },
    );
  }

  async forProduct(productId: string) {
    const count = await this.prisma.productReview.count({
      where: { productId, status: ReviewStatus.APPROVED },
    });
    if (count < MIN_REVIEWS_FOR_SUMMARY) return null;

    let row = await this.prisma.reviewSummary.findUnique({ where: { productId } });
    if (!row || row.reviewsCount !== count) {
      const d = await this.compute(productId);
      row = await this.prisma.reviewSummary.upsert({
        where: { productId },
        create: {
          productId,
          summary: templateSummary(d),
          source: 'rules',
          digest: d as unknown as Prisma.InputJsonValue,
          reviewsCount: d.count,
        },
        update: {
          summary: templateSummary(d),
          source: 'rules',
          digest: d as unknown as Prisma.InputJsonValue,
          reviewsCount: d.count,
        },
      });
    }
    return this.serialize(row);
  }

  /** Nightly: let the model rephrase summaries still in the rules' words. */
  async rephraseStale(limit = 100): Promise<number> {
    if (!this.phraser.enabled) return 0;
    const rows = await this.prisma.reviewSummary.findMany({
      where: { source: 'rules' },
      include: { product: { select: { title: true } } },
      orderBy: { reviewsCount: 'desc' },
      take: limit,
    });
    let done = 0;
    for (const row of rows) {
      const excerpts = await this.excerpts(row.productId);
      const text = await this.phraser.phrase(
        row.product.title,
        row.digest as unknown as ReviewDigest,
        excerpts,
      );
      if (!text) continue;
      const updated = await this.prisma.reviewSummary.updateMany({
        // Only if no new review arrived meanwhile: the rephrasing was of
        // these figures.
        where: { productId: row.productId, reviewsCount: row.reviewsCount, source: 'rules' },
        data: { summary: text, source: 'model' },
      });
      done += updated.count;
    }
    return done;
  }

  private async compute(productId: string): Promise<ReviewDigest> {
    const reviews = await this.prisma.productReview.findMany({
      where: { productId, status: ReviewStatus.APPROVED },
      select: { rating: true, title: true, body: true, fit: true },
      orderBy: { createdAt: 'desc' },
      take: 500,
    });
    return digest(
      reviews.map((review) => ({
        rating: review.rating,
        text: [review.title, review.body].filter(Boolean).join('. '),
        fit: review.fit,
      })),
    );
  }

  private async excerpts(productId: string): Promise<string[]> {
    const rows = await this.prisma.productReview.findMany({
      where: { productId, status: ReviewStatus.APPROVED, body: { not: null } },
      select: { body: true },
      orderBy: [{ helpfulCount: 'desc' }, { createdAt: 'desc' }],
      take: EXCERPTS,
    });
    return rows
      .map((row) => (row.body ?? '').trim().slice(0, 240))
      .filter((text) => text.length > 0);
  }

  private serialize(row: {
    summary: string;
    source: string;
    digest: Prisma.JsonValue;
    reviewsCount: number;
  }) {
    const d = row.digest as unknown as ReviewDigest;
    return {
      summary: row.summary,
      // Said so in the app: «ملخّص آلي».
      generated_by: row.source === 'model' ? 'ai' : 'rules',
      reviews_count: row.reviewsCount,
      average: d.average,
      fit: d.fit
        ? {
            small: d.fit.small,
            true_to_size: d.fit.trueToSize,
            large: d.fit.large,
            votes: d.fit.votes,
          }
        : null,
      praised: d.praised.map((key) => ({ key, label: ASPECT_AR[key] })),
      criticised: d.criticised.map((key) => ({ key, label: ASPECT_AR[key] })),
    };
  }
}
