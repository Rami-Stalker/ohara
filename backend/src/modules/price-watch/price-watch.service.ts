import {
  BadRequestException,
  Injectable,
  Logger,
  NotFoundException,
} from '@nestjs/common';
import {
  Currency,
  NotificationCategory,
  NotificationChannel,
  NotificationType,
  Prisma,
} from '@prisma/client';
import { Money } from '../../common/money';
import { PrismaService } from '../../prisma/prisma.service';
import { NotificationsService } from '../notifications/notifications.service';
import { ExchangeRateService } from '../pricing/exchange-rate.service';
import {
  DailyPrice,
  alertDue,
  damascusDay,
  suggestedTargets,
  summarise,
} from './price-history';

/** At most this many alerts per woman — a watch list, not a catalogue. */
export const MAX_PRICE_ALERTS = 50;

/**
 * «سجل السعر» and «نبّهيني إذا نزل السعر».
 *
 * ## The history
 *
 * One row per product per Damascus day: the lowest and highest price any live
 * offer had that day, in SYP. Written hourly by the sampler and immediately
 * when a seller lowers a price, with `LEAST` / `GREATEST` so two writers
 * cannot lose each other's figure. The current price is computed from live,
 * in-stock offers, so the history records what a shopper could actually have
 * paid that day — an offer with nothing left to sell is not a price.
 *
 * ## Alerts
 *
 * She names a price; when the cheapest live offer reaches it she is told
 * once, and the alert is spent — re-arming is one tap. A seller lowering a
 * price triggers the check at once, so the alert is not an hour late.
 */
@Injectable()
export class PriceWatchService {
  private readonly logger = new Logger(PriceWatchService.name);

  constructor(
    private readonly prisma: PrismaService,
    private readonly rates: ExchangeRateService,
    private readonly notifications: NotificationsService,
  ) {}

  /**
   * The cheapest live, in-stock offer for each product, in SYP. Products with
   * nothing buyable are absent from the map.
   */
  async currentLowSyp(productIds: readonly string[]): Promise<Map<string, number>> {
    const result = new Map<string, number>();
    if (productIds.length === 0) return result;
    const rows = await this.prisma.$queryRaw<
      { product_id: string; currency: Currency; low: Prisma.Decimal; high: Prisma.Decimal }[]
    >`
      SELECT o.product_id, o.currency, MIN(o.price) AS low, MAX(o.price) AS high
        FROM seller_offers o
       WHERE o.product_id = ANY(${productIds as string[]}::uuid[])
         AND o.status = 'ACTIVE'
         AND o.is_active
         AND o.stock > 0
       GROUP BY o.product_id, o.currency`;
    for (const row of rows) {
      const syp = await this.toSyp(Money.of(row.low, row.currency));
      const existing = result.get(row.product_id);
      if (existing === undefined || syp < existing) result.set(row.product_id, syp);
    }
    return result;
  }

  /**
   * Writes today's row for these products and rings any alert they meet.
   * Called hourly for the whole catalogue and at once for a price cut.
   */
  async record(productIds: readonly string[], now = new Date()): Promise<number> {
    const prices = await this.currentLowSyp(productIds);
    const day = damascusDay(now);
    for (const [productId, price] of prices) {
      await this.prisma.$executeRaw`
        INSERT INTO product_price_daily (product_id, day, low_syp, high_syp, last_syp)
        VALUES (${productId}::uuid, ${day}::date, ${price}, ${price}, ${price})
        ON CONFLICT (product_id, day) DO UPDATE
          SET low_syp  = LEAST(product_price_daily.low_syp, EXCLUDED.low_syp),
              high_syp = GREATEST(product_price_daily.high_syp, EXCLUDED.high_syp),
              last_syp = EXCLUDED.last_syp`;
    }
    await this.checkAlerts(prices);
    return prices.size;
  }

  /** The hourly pass, in pages so a large catalogue never loads at once. */
  async sampleAll(now = new Date()): Promise<number> {
    let cursor: string | undefined;
    let written = 0;
    for (;;) {
      const page = await this.prisma.product.findMany({
        where: { status: 'ACTIVE', offers: { some: { status: 'ACTIVE' } } },
        select: { id: true },
        orderBy: { id: 'asc' },
        take: 500,
        ...(cursor ? { cursor: { id: cursor }, skip: 1 } : {}),
      });
      if (page.length === 0) break;
      written += await this.record(
        page.map((row) => row.id),
        now,
      );
      cursor = page[page.length - 1].id;
    }
    return written;
  }

  /** `GET /products/:id/price-history` — the chart and its badge. */
  async history(productId: string, days: number) {
    const span = Math.min(Math.max(Math.trunc(days) || 30, 7), 180);
    const since = new Date(Date.now() - span * 86_400_000);
    const [rows, current] = await Promise.all([
      this.prisma.productPriceDaily.findMany({
        where: { productId, day: { gte: since } },
        orderBy: { day: 'asc' },
      }),
      this.currentLowSyp([productId]),
    ]);
    const points: DailyPrice[] = rows.map((row) => ({
      day: row.day.toISOString().slice(0, 10),
      low: Number(row.lowSyp),
      high: Number(row.highSyp),
    }));
    const now = current.get(productId) ?? null;
    const summary = summarise(points, now);
    const money = (value: number | null) =>
      value === null ? null : Money.of(value, Currency.SYP).toJSON();
    return {
      currency: Currency.SYP,
      days: span,
      current: money(now),
      lowest: money(summary.lowest),
      highest: money(summary.highest),
      is_lowest: summary.isLowest,
      below_high_percent: summary.belowHighPct,
      days_tracked: summary.daysTracked,
      suggested_targets: now === null ? [] : suggestedTargets(now).map(money),
      points: points.map((point) => ({
        day: point.day,
        low: money(point.low),
        high: money(point.high),
      })),
    };
  }

  // ── Alerts ──────────────────────────────────────────────────────────────

  async listAlerts(userId: string) {
    const alerts = await this.prisma.priceAlert.findMany({
      where: { userId },
      include: {
        product: {
          select: {
            id: true,
            title: true,
            media: { orderBy: { sortOrder: 'asc' }, take: 1, select: { url: true } },
          },
        },
      },
      orderBy: { createdAt: 'desc' },
      take: MAX_PRICE_ALERTS,
    });
    const current = await this.currentLowSyp(alerts.map((alert) => alert.productId));
    return alerts.map((alert) => this.serializeAlert(alert, current.get(alert.productId) ?? null));
  }

  /** Sets (or re-arms) her alert on one product. */
  async setAlert(userId: string, productId: string, target: number) {
    if (!Number.isFinite(target) || target <= 0) {
      throw new BadRequestException('Name a price above zero');
    }
    const product = await this.prisma.product.findFirst({
      where: { id: productId, status: 'ACTIVE' },
      select: { id: true },
    });
    if (!product) throw new NotFoundException('Product not found');
    const current = (await this.currentLowSyp([productId])).get(productId) ?? null;
    if (current !== null && target >= current) {
      throw new BadRequestException({
        code: 'TARGET_NOT_BELOW_PRICE',
        message: 'اختاري سعر أقل من السعر الحالي.',
      });
    }
    const count = await this.prisma.priceAlert.count({
      where: { userId, productId: { not: productId } },
    });
    if (count >= MAX_PRICE_ALERTS) {
      throw new BadRequestException({
        code: 'TOO_MANY_PRICE_ALERTS',
        message: `عندكِ ${MAX_PRICE_ALERTS} تنبيه — احذفي واحد لتضيفي غيره.`,
      });
    }
    const targetSyp = new Prisma.Decimal(target).toDecimalPlaces(0);
    const alert = await this.prisma.priceAlert.upsert({
      where: { userId_productId: { userId, productId } },
      create: { userId, productId, targetSyp },
      update: { targetSyp, triggeredAt: null, notifiedPriceSyp: null },
      include: {
        product: {
          select: {
            id: true,
            title: true,
            media: { orderBy: { sortOrder: 'asc' }, take: 1, select: { url: true } },
          },
        },
      },
    });
    return this.serializeAlert(alert, current);
  }

  async removeAlert(userId: string, productId: string) {
    await this.prisma.priceAlert.deleteMany({ where: { userId, productId } });
    return { product_id: productId, removed: true };
  }

  /** Rings every armed alert these prices meet, once each. */
  private async checkAlerts(prices: Map<string, number>): Promise<void> {
    if (prices.size === 0) return;
    const armed = await this.prisma.priceAlert.findMany({
      where: { productId: { in: [...prices.keys()] }, triggeredAt: null },
      include: { product: { select: { id: true, title: true } } },
    });
    for (const alert of armed) {
      const price = prices.get(alert.productId) ?? null;
      if (!alertDue(Number(alert.targetSyp), price)) continue;
      const claimed = await this.prisma.priceAlert.updateMany({
        where: { id: alert.id, triggeredAt: null },
        data: { triggeredAt: new Date(), notifiedPriceSyp: price! },
      });
      if (claimed.count === 0) continue;
      const formatted = Money.of(price!, Currency.SYP).toString();
      try {
        await this.notifications.dispatch(alert.userId, {
          user_ids: [alert.userId],
          channels: [NotificationChannel.IN_APP, NotificationChannel.PUSH],
          type: NotificationType.promo,
          title: 'وصل السعر اللي استنيتيه 🔔',
          body: `«${alert.product.title}» صار بـ ${formatted}.`,
          payload: { product_id: alert.productId },
          // She asked for exactly this; it is not a campaign to be capped.
          category: NotificationCategory.TRANSACTIONAL,
        });
      } catch (error) {
        this.logger.warn(`Price alert failed: ${(error as Error).message}`);
      }
    }
  }

  private serializeAlert(
    alert: {
      productId: string;
      targetSyp: Prisma.Decimal;
      triggeredAt: Date | null;
      notifiedPriceSyp: Prisma.Decimal | null;
      createdAt: Date;
      product: { id: string; title: string; media: { url: string }[] };
    },
    current: number | null,
  ) {
    return {
      product_id: alert.productId,
      title: alert.product.title,
      image: alert.product.media[0]?.url ?? null,
      target: Money.of(alert.targetSyp, Currency.SYP).toJSON(),
      current: current === null ? null : Money.of(current, Currency.SYP).toJSON(),
      triggered: alert.triggeredAt !== null,
      triggered_at: alert.triggeredAt?.toISOString() ?? null,
      created_at: alert.createdAt.toISOString(),
    };
  }

  private async toSyp(amount: Money): Promise<number> {
    if (amount.currency === Currency.SYP) return amount.toUnsafeNumber();
    try {
      return (await this.rates.toSyp(amount)).toUnsafeNumber();
    } catch {
      // No rate configured: a USD offer cannot be compared, so it is skipped
      // rather than counted at a made-up rate.
      return Number.POSITIVE_INFINITY;
    }
  }
}
