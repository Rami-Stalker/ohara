import { Injectable, Logger, Optional } from '@nestjs/common';
import { OfferStatus, Prisma } from '@prisma/client';
import { CANCELLED_STATUSES } from '../../common/money/order-status';
import { Money } from '../../common/money';
import { PrismaService } from '../../prisma/prisma.service';
import { NotificationsService } from '../notifications/notifications.service';

/** How far back a listing's pace of sale is read. */
export const FORECAST_WINDOW_DAYS = 28;

/**
 * Days of stock she needs beyond her own preparation time to restock
 * without a gap: finding the supplier, the delivery to her shop.
 */
export const RESTOCK_BUFFER_DAYS = 5;

/** A listing that has not sold lately counts as low only below this. */
const STILL_LOW_WITHOUT_SALES = 3;

/** The same forecast is not repeated to her more often than this. */
const ALERT_EVERY_MS = 3 * 24 * 60 * 60_000;

export interface StockRisk {
  offerId: string;
  productId: string;
  sellerId: string;
  title: string;
  imageUrl: string;
  stock: number;
  /** Units sold in the window, per day. */
  dailySales: number;
  soldInWindow: number;
  /** When it runs out at this pace; null when it is not selling. */
  daysLeft: number | null;
  /** Her preparation time plus the restock buffer: the warning horizon. */
  horizonDays: number;
  price: Money;
  stockAlertedAt: Date | null;
}

/**
 * «بهالمعدل بتخلص خلال ٤ أيام» — stock read against how fast it sells.
 *
 * The dashboard used to flag anything with ten or fewer left. That called a
 * shawl that sells once a month urgent at nine, and said nothing about a
 * dress with thirty left that sells eight a day. A listing is at risk when it
 * will run out before she could get more in — her own preparation time for
 * it, plus a few days to restock — or when it already has and was selling.
 */
@Injectable()
export class StockForecastService {
  private readonly logger = new Logger(StockForecastService.name);

  constructor(
    private readonly prisma: PrismaService,
    @Optional() private readonly notifications?: NotificationsService,
  ) {}

  /** Her listings at risk, the most urgent first. */
  async atRisk(sellerId: string, limit = 6): Promise<StockRisk[]> {
    return (await this.forecast({ sellerId })).slice(0, limit);
  }

  /**
   * Tells each seller, once every few days, about the listings that will run
   * out before she can restock. One notice per seller, naming the most urgent.
   */
  async alertDue(now = new Date()): Promise<number> {
    const risks = (await this.forecast({}, now)).filter(
      (risk) =>
        // Only what is selling: a forecast, not a stock count.
        risk.soldInWindow > 0 &&
        (risk.stockAlertedAt === null ||
          now.getTime() - risk.stockAlertedAt.getTime() >= ALERT_EVERY_MS),
    );
    const bySeller = new Map<string, StockRisk[]>();
    for (const risk of risks) {
      bySeller.set(risk.sellerId, [...(bySeller.get(risk.sellerId) ?? []), risk]);
    }

    let told = 0;
    for (const [sellerId, items] of bySeller) {
      // Claimed before the notice, conditional on not having been claimed
      // since: a catch-up run on waking must not tell her twice.
      const claimed = await this.prisma.sellerOffer.updateMany({
        where: {
          id: { in: items.map((item) => item.offerId) },
          OR: [
            { stockAlertedAt: null },
            { stockAlertedAt: { lte: new Date(now.getTime() - ALERT_EVERY_MS) } },
          ],
        },
        data: { stockAlertedAt: now },
      });
      if (claimed.count === 0) continue;

      const first = items[0];
      const body =
        first.stock === 0
          ? `«${first.title}» خلص وكان عم ينباع.`
          : `«${first.title}» بيخلص خلال ${Math.max(1, Math.round(first.daysLeft ?? 0))} يوم تقريباً بهالمعدل.`;
      try {
        await this.notifications?.notifyAccount({
          userId: sellerId,
          title:
            items.length === 1
              ? 'منتج قرّب يخلص'
              : `${items.length} منتجات قرّبت تخلص`,
          body,
          data: {
            kind: 'stock_forecast',
            offer_ids: items.map((item) => item.offerId),
            deep_link: 'reem://seller/products',
          },
        });
        told += 1;
      } catch (error) {
        this.logger.warn(`Stock notice failed: ${(error as Error).message}`);
      }
    }
    return told;
  }

  private async forecast(
    scope: { sellerId?: string },
    now = new Date(),
  ): Promise<StockRisk[]> {
    const since = new Date(now.getTime() - FORECAST_WINDOW_DAYS * 24 * 60 * 60_000);
    const sold = await this.prisma.orderItem.groupBy({
      by: ['offerId'],
      where: {
        offerId: { not: null },
        sellerOrder: {
          createdAt: { gte: since },
          status: { notIn: [...CANCELLED_STATUSES] },
          ...(scope.sellerId && { sellerId: scope.sellerId }),
        },
      },
      _sum: { quantity: true },
    });
    const soldBy = new Map(
      sold.map((row) => [row.offerId as string, row._sum.quantity ?? 0]),
    );

    const where: Prisma.SellerOfferWhereInput = {
      ...(scope.sellerId && { sellerId: scope.sellerId }),
      status: { in: [OfferStatus.ACTIVE, OfferStatus.OUT_OF_STOCK] },
      OR: [
        { id: { in: [...soldBy.keys()] } },
        // Not selling lately, but nearly gone: still worth a line on her
        // dashboard, though never a notification.
        ...(scope.sellerId ? [{ stock: { lte: STILL_LOW_WITHOUT_SALES } }] : []),
      ],
    };
    const offers = await this.prisma.sellerOffer.findMany({
      where,
      select: {
        id: true,
        sellerId: true,
        stock: true,
        handlingDays: true,
        price: true,
        currency: true,
        stockAlertedAt: true,
        product: {
          select: {
            id: true,
            title: true,
            media: { orderBy: { sortOrder: 'asc' }, take: 1, select: { url: true } },
          },
        },
      },
      take: 2000,
    });

    const risks: StockRisk[] = [];
    for (const offer of offers) {
      const soldInWindow = soldBy.get(offer.id) ?? 0;
      const dailySales = soldInWindow / FORECAST_WINDOW_DAYS;
      const daysLeft = dailySales > 0 ? offer.stock / dailySales : null;
      const horizonDays = Math.max(offer.handlingDays, 1) + RESTOCK_BUFFER_DAYS;
      const atRisk =
        dailySales > 0
          ? offer.stock === 0 || (daysLeft as number) <= horizonDays
          : offer.stock <= STILL_LOW_WITHOUT_SALES;
      if (!atRisk) continue;
      risks.push({
        offerId: offer.id,
        productId: offer.product.id,
        sellerId: offer.sellerId,
        title: offer.product.title,
        imageUrl: offer.product.media[0]?.url ?? '',
        stock: offer.stock,
        dailySales,
        soldInWindow,
        daysLeft,
        horizonDays,
        price: Money.of(offer.price, offer.currency),
        stockAlertedAt: offer.stockAlertedAt,
      });
    }
    // Sold out and selling first, then the soonest to run out, then the
    // quiet ones by how few are left.
    return risks.sort((a, b) => urgency(a) - urgency(b));
  }
}

function urgency(risk: StockRisk): number {
  if (risk.stock === 0 && risk.dailySales > 0) return -1;
  if (risk.daysLeft !== null) return risk.daysLeft;
  return 10_000 + risk.stock;
}
