import { Injectable } from '@nestjs/common';
import {
  ReturnReason,
  ReturnStatus,
  ReviewFit,
  ReviewStatus,
} from '@prisma/client';
import { CANCELLED_STATUSES } from '../../../common/money/order-status';
import { PrismaService } from '../../../prisma/prisma.service';

/** How far back returns are read. Long enough to hold a pattern. */
export const RETURN_LESSON_WINDOW_DAYS = 90;

/** A reason has to recur before it is a lesson, not an accident. */
const MIN_RETURNS_FOR_LESSON = 2;

/** …and be a real share of what sold. */
const MIN_RETURN_RATE = 0.1;

/** Returns that are a customer's request, not a refused one. */
const COUNTED: ReturnStatus[] = [
  ReturnStatus.REQUESTED,
  ReturnStatus.APPROVED,
  ReturnStatus.IN_TRANSIT,
  ReturnStatus.RECEIVED,
  ReturnStatus.REFUNDED,
  ReturnStatus.EXCHANGED,
];

/** What she can change about a listing, by why it keeps coming back. */
export type ReturnFix =
  | 'size_runs_small'
  | 'size_runs_large'
  | 'size_guidance'
  | 'photos_and_description'
  | 'quality_check'
  | 'packaging'
  | 'packing_check'
  | 'handling_time';

export interface ReturnLesson {
  productId: string;
  title: string;
  sold: number;
  returned: number;
  returnRate: number;
  reason: ReturnReason;
  reasonCount: number;
  fix: ReturnFix;
  /** For a size problem: which way the reviews say it fits, when they agree. */
  fitSignal: { small: number; trueToSize: number; large: number } | null;
}

/**
 * «ليش عم ترجع؟» — her returns, read as things she can fix on the listing.
 *
 * The returns desk showed each return as a case to decide and nothing more,
 * so the same dress came back for the same reason month after month. Here a
 * reason that recurs on one listing, as a real share of what it sold, is
 * turned into the one change that addresses it. A change of mind is left
 * out: there is nothing on the listing to fix.
 */
@Injectable()
export class ReturnLessonsService {
  constructor(private readonly prisma: PrismaService) {}

  async lessons(sellerId: string, now = new Date()): Promise<ReturnLesson[]> {
    const since = new Date(
      now.getTime() - RETURN_LESSON_WINDOW_DAYS * 24 * 60 * 60_000,
    );

    const [returnedRows, soldRows] = await Promise.all([
      this.prisma.returnItem.findMany({
        where: {
          request: {
            createdAt: { gte: since },
            status: { in: COUNTED },
            reason: { not: ReturnReason.CHANGED_MIND },
            sellerOrder: { sellerId },
          },
        },
        select: {
          quantity: true,
          request: { select: { reason: true } },
          orderItem: { select: { productId: true } },
        },
      }),
      this.prisma.orderItem.groupBy({
        by: ['productId'],
        where: {
          productId: { not: null },
          sellerOrder: {
            sellerId,
            createdAt: { gte: since },
            status: { notIn: [...CANCELLED_STATUSES] },
          },
        },
        _sum: { quantity: true },
      }),
    ]);

    const sold = new Map(
      soldRows.map((row) => [row.productId as string, row._sum.quantity ?? 0]),
    );
    const byProduct = new Map<string, Map<ReturnReason, number>>();
    for (const row of returnedRows) {
      const productId = row.orderItem.productId;
      if (!productId) continue;
      const reasons =
        byProduct.get(productId) ?? new Map<ReturnReason, number>();
      reasons.set(
        row.request.reason,
        (reasons.get(row.request.reason) ?? 0) + row.quantity,
      );
      byProduct.set(productId, reasons);
    }

    const candidates: Omit<ReturnLesson, 'title' | 'fix' | 'fitSignal'>[] = [];
    for (const [productId, reasons] of byProduct) {
      const returned = [...reasons.values()].reduce((a, b) => a + b, 0);
      const units = Math.max(sold.get(productId) ?? 0, returned);
      const [reason, reasonCount] = [...reasons.entries()].sort(
        (a, b) => b[1] - a[1],
      )[0];
      const returnRate = returned / units;
      if (
        reasonCount < MIN_RETURNS_FOR_LESSON ||
        returnRate < MIN_RETURN_RATE
      ) {
        continue;
      }
      candidates.push({
        productId,
        sold: units,
        returned,
        returnRate,
        reason,
        reasonCount,
      });
    }
    if (candidates.length === 0) return [];

    const ids = candidates.map((c) => c.productId);
    const [products, fits] = await Promise.all([
      this.prisma.product.findMany({
        where: { id: { in: ids } },
        select: { id: true, title: true },
      }),
      this.prisma.productReview.groupBy({
        by: ['productId', 'fit'],
        where: {
          productId: { in: ids },
          status: ReviewStatus.APPROVED,
          fit: { not: null },
        },
        _count: { _all: true },
      }),
    ]);
    const titles = new Map(products.map((p) => [p.id, p.title]));

    return candidates
      .map((candidate) => {
        const fitSignal =
          candidate.reason === ReturnReason.SIZE_ISSUE
            ? this.fitFor(candidate.productId, fits)
            : null;
        return {
          ...candidate,
          title: titles.get(candidate.productId) ?? '',
          fitSignal,
          fix: fixFor(candidate.reason, fitSignal),
        };
      })
      .sort((a, b) => b.returnRate - a.returnRate || b.returned - a.returned);
  }

  private fitFor(
    productId: string,
    rows: {
      productId: string;
      fit: ReviewFit | null;
      _count: { _all: number };
    }[],
  ) {
    const count = (fit: ReviewFit) =>
      rows.find((row) => row.productId === productId && row.fit === fit)?._count
        ._all ?? 0;
    const signal = {
      small: count(ReviewFit.RUNS_SMALL),
      trueToSize: count(ReviewFit.TRUE_TO_SIZE),
      large: count(ReviewFit.RUNS_LARGE),
    };
    return signal.small + signal.trueToSize + signal.large > 0 ? signal : null;
  }
}

/**
 * The one change that answers a reason. For size, the reviews decide the
 * direction when most of them agree; otherwise the advice is measurements.
 */
export function fixFor(
  reason: ReturnReason,
  fit: { small: number; trueToSize: number; large: number } | null,
): ReturnFix {
  switch (reason) {
    case ReturnReason.SIZE_ISSUE: {
      if (fit) {
        const total = fit.small + fit.trueToSize + fit.large;
        if (fit.small / total > 0.5) return 'size_runs_small';
        if (fit.large / total > 0.5) return 'size_runs_large';
      }
      return 'size_guidance';
    }
    case ReturnReason.NOT_AS_DESCRIBED:
      return 'photos_and_description';
    case ReturnReason.DEFECTIVE:
      return 'quality_check';
    case ReturnReason.DAMAGED_IN_TRANSIT:
      return 'packaging';
    case ReturnReason.WRONG_ITEM:
      return 'packing_check';
    case ReturnReason.LATE_DELIVERY:
      return 'handling_time';
    default:
      return 'photos_and_description';
  }
}
