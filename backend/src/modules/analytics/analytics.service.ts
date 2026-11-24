import { BadRequestException, Injectable } from '@nestjs/common';
import {
  AnalyticsEventType,
  AnalyticsExportFormat,
  Currency,
  OrderStatus,
  Prisma,
  SellerOrderStatus,
  UserRole,
} from '@prisma/client';
import { PrismaService } from '../../prisma/prisma.service';
import {
  CANCELLED_STATUSES,
  Money,
  REVENUE_STATUSES,
} from '../../common/money';
import { PLATFORM_TIMEZONE } from '../customer-intelligence/customer-facts.service';
import { daysIn, startOfPlatformDay } from './platform-day';
import {
  AnalyticsExportQueryDto,
  AnalyticsQueryDto,
  TrackAnalyticsEventDto,
} from './dto/analytics.dto';

interface AnalyticsUser {
  id: string;
  role: UserRole;
}

interface DateRange {
  start: Date;
  end: Date;
}

/**
 * Revenue is a property of a SUB-ORDER: one seller can have delivered while
 * another is still preparing, so "was this order revenue?" is not a question
 * the parent row can answer.
 */
const revenueStatuses = [...REVENUE_STATUSES];

/**
 * Sub-orders whose goods came back, or whose money is going back.
 *
 * Booked as sales when they were made and subtracted as refunds now, so gross
 * stays a record of what was sold and net says what was kept.
 */
const refundStatuses: SellerOrderStatus[] = [
  SellerOrderStatus.RETURNED,
  SellerOrderStatus.REFUND_PENDING,
  SellerOrderStatus.REFUNDED,
];

/**
 * Everything that was a real sale at some point: realised, or realised and
 * then disputed or sent back. Excludes what never got past the seller
 * (new, awaiting confirmation), failed at the door, or was cancelled.
 */
const bookedStatuses: SellerOrderStatus[] = [
  ...REVENUE_STATUSES,
  SellerOrderStatus.RETURN_REQUESTED,
  SellerOrderStatus.RETURN_IN_TRANSIT,
  SellerOrderStatus.DISPUTED,
  ...refundStatuses,
];

/**
 * The events a phone may report about itself.
 *
 * Everything else is written by the server at the moment it happens — a
 * product page opening, a cart line, a search, an order. Accepting those from
 * a client too would count them twice, and accepting `ORDER_PLACED` would let
 * anyone with an account write a competitor's conversion rate.
 */
export const CLIENT_TRACKABLE_EVENTS: ReadonlySet<AnalyticsEventType> = new Set([
  AnalyticsEventType.APP_OPEN,
  AnalyticsEventType.CHECKOUT_START,
  AnalyticsEventType.SELLER_VIEW,
  AnalyticsEventType.CAMPAIGN_OPEN,
  AnalyticsEventType.CAMPAIGN_CLICK,
  AnalyticsEventType.PRODUCT_IMPRESSION,
  AnalyticsEventType.PRODUCT_SHARE,
  AnalyticsEventType.CUSTOM,
]);

/**
 * The widest window one report may span.
 *
 * Every report aggregates in Postgres and returns a row per day, product,
 * seller, status or cohort — never a row per order — so the window bounds the
 * work the database does, not the memory this process needs.
 */
const MAX_RANGE_DAYS = 366;

/** A platform-day label (`YYYY-MM-DD`) of a stored UTC timestamp, in SQL. */
function sqlDay(column: Prisma.Sql): Prisma.Sql {
  return Prisma.sql`to_char((${column} AT TIME ZONE 'UTC') AT TIME ZONE ${PLATFORM_TIMEZONE}, 'YYYY-MM-DD')`;
}

/** A status list as SQL, compared on the enum's name. */
function sqlStatuses(statuses: readonly string[]): Prisma.Sql {
  return Prisma.sql`(${Prisma.join(statuses.map((status) => Prisma.sql`${status}`))})`;
}

/** Money rows from SQL, one per currency, in a stable order. */
function totalsFrom(
  rows: readonly { currency: Currency; amount: Prisma.Decimal | null }[],
): CurrencyTotals {
  const totals: CurrencyTotals = new Map();
  for (const row of [...rows].sort((a, b) => a.currency.localeCompare(b.currency))) {
    addTo(totals, Money.of(row.amount ?? 0, row.currency));
  }
  return totals;
}

/** The most JSON a client event may carry. */
const MAX_METADATA_BYTES = 2_048;

/** Money is aggregated within a currency, never across. */
type CurrencyTotals = Map<Currency, Money>;

function addTo(totals: CurrencyTotals, amount: Money): void {
  const running = totals.get(amount.currency);
  totals.set(amount.currency, running ? running.plus(amount) : amount);
}

function serializeTotals(totals: CurrencyTotals) {
  return [...totals.values()].map((total) => total.toJSON());
}

/** `588,860 SYP + 120 USD` — a money list as a person reads it. */
function formatTotals(totals: { amount: string; currency: Currency }[]): string {
  if (totals.length === 0) return '0';
  return totals
    .map(
      (total) =>
        `${Number(total.amount).toLocaleString('en-US', {
          maximumFractionDigits: 2,
        })} ${total.currency}`,
    )
    .join(' + ');
}

/**
 * A spreadsheet cell. A cell that opens with `=`, `+`, `-` or `@` is a formula
 * to Excel, and product titles are typed by sellers — so those are prefixed
 * with an apostrophe rather than executed on an operator's machine.
 */
function safeCell(value: string): string {
  return /^[=+\-@\t\r]/.test(value) ? `'${value}` : value;
}

function csvCell(value: string): string {
  const safe = safeCell(value);
  return /[",\r\n]/.test(safe) ? `"${safe.replace(/"/g, '""')}"` : safe;
}

function tsvCell(value: string): string {
  return safeCell(value).replace(/[\t\r\n]+/g, ' ');
}

@Injectable()
export class AnalyticsService {
  constructor(private readonly prisma: PrismaService) {}

  async track(userId: string, dto: TrackAnalyticsEventDto) {
    if (!CLIENT_TRACKABLE_EVENTS.has(dto.type)) {
      throw new BadRequestException(
        `${dto.type} is recorded by the server and cannot be reported`,
      );
    }
    let metadata: Prisma.InputJsonValue | undefined;
    if (dto.metadata !== undefined && dto.metadata !== null) {
      const json = JSON.stringify(dto.metadata) ?? '';
      if (Buffer.byteLength(json) > MAX_METADATA_BYTES) {
        throw new BadRequestException('Event metadata is too large');
      }
      metadata = dto.metadata as Prisma.InputJsonValue;
    }
    const event = await this.prisma.analyticsEvent.create({
      data: {
        type: dto.type,
        userId,
        sessionId: dto.session_id,
        productId: dto.product_id,
        sellerId: dto.seller_id,
        orderId: dto.order_id,
        source: dto.source,
        metadata,
      },
    });
    return { id: event.id, tracked_at: event.createdAt.toISOString() };
  }

  /**
   * One `ORDER_PLACED` per seller in the order — the funnel is counted in
   * seller checkouts, the same unit the client reports `CHECKOUT_START` in,
   * so a seller's own funnel and the platform's add up.
   */
  async recordOrderPlaced(orderId: string, userId: string | null) {
    const subOrders = await this.prisma.sellerOrder.findMany({
      where: { orderId },
      select: { sellerId: true },
    });
    if (subOrders.length === 0) return;
    await this.prisma.analyticsEvent.createMany({
      data: subOrders.map((sub) => ({
        type: AnalyticsEventType.ORDER_PLACED,
        userId,
        sellerId: sub.sellerId,
        orderId,
        source: 'checkout',
      })),
    });
  }

  async dashboard(query: AnalyticsQueryDto, user: AnalyticsUser) {
    const range = this.range(query);
    const sellerId = this.sellerScope(query, user);
    const [
      sales,
      revenue,
      productPerformance,
      sellerPerformance,
      customers,
      conversion,
      funnel,
      retention,
      cohorts,
      realtime,
    ] = await Promise.all([
      this.sales(query, user),
      this.revenue(query, user),
      this.productPerformance(query, user),
      this.sellerPerformance(query, user),
      this.customerAnalytics(query, user),
      this.conversion(query, user),
      this.funnel(query, user),
      this.retention(query, user),
      this.cohorts(query, user),
      this.realtime(user),
    ]);

    return {
      range: {
        start: range.start.toISOString(),
        end: range.end.toISOString(),
      },
      seller_id: sellerId,
      sales,
      revenue,
      product_performance: productPerformance,
      seller_performance: sellerPerformance,
      customers,
      conversion,
      funnel,
      retention,
      cohorts,
      realtime,
    };
  }

  /**
   * Orders and revenue over the window.
   *
   * Read from sub-orders, never from the parent order: an order holds several
   * sellers' parcels, and summing `order.grand_total` handed a seller every
   * other boutique's sales and the shipping on top. Revenue is item value on
   * realised sub-orders; an order counts once however many parcels it has.
   */
  async sales(query: AnalyticsQueryDto, user: AnalyticsUser) {
    const range = this.range(query);
    const window = this.subOrderSql(query, user, range);
    const revenueOnly = Prisma.sql`so.status::text IN ${sqlStatuses(revenueStatuses)}`;

    const [perDay, revenuePerDay, byStatus, counts, paidPerCurrency] = await Promise.all([
      this.prisma.$queryRaw<Array<{ day: string; orders: number }>>`
        SELECT ${sqlDay(Prisma.sql`so.created_at`)} AS day,
               count(DISTINCT so.order_id)::int AS orders
          FROM seller_orders so
         WHERE ${window}
         GROUP BY 1`,
      this.prisma.$queryRaw<
        Array<{ day: string; currency: Currency; amount: Prisma.Decimal }>
      >`
        SELECT ${sqlDay(Prisma.sql`so.created_at`)} AS day,
               so.currency::text AS currency, sum(so.items_subtotal) AS amount
          FROM seller_orders so
         WHERE ${window} AND ${revenueOnly}
         GROUP BY 1, 2`,
      // In the order each status first appeared, as the list always read.
      this.prisma.$queryRaw<Array<{ status: string; count: number }>>`
        SELECT so.status::text AS status, count(*)::int AS count
          FROM seller_orders so
         WHERE ${window}
         GROUP BY so.status
         ORDER BY min(so.created_at), so.status`,
      this.prisma.$queryRaw<Array<{ orders: number; paid: number }>>`
        SELECT count(DISTINCT so.order_id)::int AS orders,
               count(DISTINCT so.order_id) FILTER (WHERE ${revenueOnly})::int AS paid
          FROM seller_orders so
         WHERE ${window}`,
      this.prisma.$queryRaw<
        Array<{ currency: Currency; orders: number; amount: Prisma.Decimal }>
      >`
        SELECT so.currency::text AS currency,
               count(DISTINCT so.order_id)::int AS orders,
               sum(so.items_subtotal) AS amount
          FROM seller_orders so
         WHERE ${window} AND ${revenueOnly}
         GROUP BY so.currency
         ORDER BY so.currency`,
    ]);

    const byDay = new Map<string, { orders: number; revenue: CurrencyTotals }>(
      daysIn(range).map((day) => [day, { orders: 0, revenue: new Map() }]),
    );
    for (const row of perDay) {
      const day = byDay.get(row.day) ?? { orders: 0, revenue: new Map() };
      day.orders = row.orders;
      byDay.set(row.day, day);
    }
    for (const row of [...revenuePerDay].sort((a, b) => a.currency.localeCompare(b.currency))) {
      const day = byDay.get(row.day) ?? { orders: 0, revenue: new Map() };
      addTo(day.revenue, Money.of(row.amount, row.currency));
      byDay.set(row.day, day);
    }

    return {
      total_orders: counts[0]?.orders ?? 0,
      paid_orders: counts[0]?.paid ?? 0,
      // Per currency, over the orders that actually earned in it.
      average_order_value: paidPerCurrency.map((row) =>
        Money.of(row.amount, row.currency)
          .dividedBy(Math.max(row.orders, 1))
          .roundForCurrency()
          .toJSON(),
      ),
      by_status: byStatus.map((row) => ({
        status: row.status.toLowerCase(),
        count: row.count,
      })),
      series: [...byDay.entries()]
        .sort(([a], [b]) => a.localeCompare(b))
        .map(([date, value]) => ({
          date,
          orders: value.orders,
          revenue: serializeTotals(value.revenue),
        })),
    };
  }

  /**
   * Gross is everything sold — realised, or realised and since sent back.
   * Refunds are the part that came back. Net is what was kept. Cancelled is
   * reported beside them, because a rising cancellation line is a finding in
   * itself, and "refunds" used to mean the value of cancelled orders.
   */
  async revenue(query: AnalyticsQueryDto, user: AnalyticsUser) {
    const range = this.range(query);
    const where = this.subOrderWhere(query, user, range);

    const [booked, refunded, cancelled, paid] = await Promise.all([
      this.prisma.sellerOrder.groupBy({
        by: ['currency'],
        where: { ...where, status: { in: bookedStatuses } },
        _sum: { itemsSubtotal: true },
      }),
      this.prisma.sellerOrder.groupBy({
        by: ['currency'],
        where: { ...where, status: { in: refundStatuses } },
        _sum: { itemsSubtotal: true },
      }),
      this.prisma.sellerOrder.groupBy({
        by: ['currency'],
        where: { ...where, status: { in: [...CANCELLED_STATUSES] } },
        _sum: { itemsSubtotal: true },
      }),
      // Paid = booked sales on orders whose payment has been captured. A
      // payment belongs to the whole order, so it is attributed through the
      // sub-order rather than summed off the payment row.
      this.prisma.sellerOrder.groupBy({
        by: ['currency'],
        where: {
          ...where,
          status: { in: bookedStatuses },
          order: { payment: { is: { status: 'PAID' } } },
        },
        _sum: { itemsSubtotal: true },
      }),
    ]);

    const totals = (
      rows: { currency: Currency; _sum: { itemsSubtotal: Prisma.Decimal | null } }[],
    ) => {
      const map: CurrencyTotals = new Map();
      for (const row of rows) {
        addTo(map, Money.of(row._sum.itemsSubtotal ?? 0, row.currency));
      }
      return map;
    };
    const grossTotals = totals(booked);
    const refundTotals = totals(refunded);

    const net: CurrencyTotals = new Map();
    for (const [currency, amount] of grossTotals) {
      net.set(
        currency,
        amount.minus(refundTotals.get(currency) ?? Money.zero(currency)),
      );
    }

    return {
      gross_revenue: serializeTotals(grossTotals),
      paid_revenue: serializeTotals(totals(paid)),
      refunds: serializeTotals(refundTotals),
      cancelled: serializeTotals(totals(cancelled)),
      net_revenue: serializeTotals(net),
    };
  }

  async productPerformance(query: AnalyticsQueryDto, user: AnalyticsUser) {
    const range = this.range(query);
    const sellerId = this.sellerScope(query, user);
    // The top twenty by units are chosen in Postgres, and only their revenue
    // per currency comes back. A deleted catalogue entry still has its
    // snapshot, so its lines group under the snapshot title instead of being
    // dropped; a product's label is the title it was last sold under.
    const rows = await this.prisma.$queryRaw<
      Array<{
        key: string;
        product_id: string | null;
        title: string;
        units: number;
        currency: Currency;
        amount: Prisma.Decimal;
      }>
    >`
      WITH lines AS (
        SELECT COALESCE(i.product_id::text, 'snapshot:' || i.title_snapshot) AS key,
               i.product_id, i.title_snapshot, i.quantity, i.line_total, i.currency,
               so.created_at, i.id
          FROM order_items i
          JOIN seller_orders so ON so.id = i.seller_order_id
         WHERE so.created_at >= ${range.start} AND so.created_at <= ${range.end}
           -- Realised sales only. A cancelled basket is not a best seller.
           AND so.status::text IN ${sqlStatuses(revenueStatuses)}
           ${sellerId ? Prisma.sql`AND so.seller_id = ${sellerId}::uuid` : Prisma.empty}
           ${query.product_id ? Prisma.sql`AND i.product_id = ${query.product_id}::uuid` : Prisma.empty}
      ),
      top AS (
        SELECT key,
               max(product_id::text) AS product_id,
               (array_agg(title_snapshot ORDER BY created_at DESC, id DESC))[1] AS title,
               sum(quantity)::int AS units
          FROM lines
         GROUP BY key
         ORDER BY units DESC, key
         LIMIT 20
      )
      SELECT t.key, t.product_id, t.title, t.units,
             l.currency::text AS currency, sum(l.line_total) AS amount
        FROM top t
        JOIN lines l ON l.key = t.key
       GROUP BY t.key, t.product_id, t.title, t.units, l.currency
       ORDER BY t.units DESC, t.key, l.currency`;

    const products = new Map<
      string,
      { product_id: string; title: string; units: number; revenue: CurrencyTotals }
    >();
    for (const row of rows) {
      const product = products.get(row.key) ?? {
        product_id: row.product_id ?? '',
        title: row.title,
        units: row.units,
        revenue: new Map(),
      };
      addTo(product.revenue, Money.of(row.amount, row.currency));
      products.set(row.key, product);
    }
    return [...products.values()].map((row) => ({
      ...row,
      revenue: serializeTotals(row.revenue),
    }));
  }

  async sellerPerformance(query: AnalyticsQueryDto, user: AnalyticsUser) {
    const range = this.range(query);
    const sellerId = this.sellerScope(query, user);

    // Seller attribution is a column on the sub-order — no join through the
    // catalog, which is what made this wrong once products became shared.
    // Units are summed per sub-order first, so joining lines cannot multiply
    // a parcel's subtotal by how many lines it had.
    const rows = await this.prisma.$queryRaw<
      Array<{
        seller_id: string;
        seller: string;
        units: number;
        currency: Currency;
        amount: Prisma.Decimal;
      }>
    >`
      WITH subs AS (
        SELECT so.id, so.seller_id, so.currency, so.items_subtotal,
               COALESCE((SELECT sum(i.quantity) FROM order_items i
                          WHERE i.seller_order_id = so.id), 0) AS units
          FROM seller_orders so
         WHERE so.created_at >= ${range.start} AND so.created_at <= ${range.end}
           AND so.status::text IN ${sqlStatuses(revenueStatuses)}
           ${sellerId ? Prisma.sql`AND so.seller_id = ${sellerId}::uuid` : Prisma.empty}
      ),
      top AS (
        SELECT seller_id, sum(units)::int AS units
          FROM subs
         GROUP BY seller_id
         ORDER BY units DESC, seller_id
         LIMIT 20
      )
      SELECT t.seller_id::text AS seller_id, u.name AS seller, t.units,
             s.currency::text AS currency, sum(s.items_subtotal) AS amount
        FROM top t
        JOIN subs s ON s.seller_id = t.seller_id
        JOIN users u ON u.id = t.seller_id
       GROUP BY t.seller_id, u.name, t.units, s.currency
       ORDER BY t.units DESC, t.seller_id, s.currency`;

    const sellers = new Map<
      string,
      { seller_id: string; seller: string; units: number; revenue: CurrencyTotals }
    >();
    for (const row of rows) {
      const seller = sellers.get(row.seller_id) ?? {
        seller_id: row.seller_id,
        seller: row.seller,
        units: row.units,
        revenue: new Map(),
      };
      addTo(seller.revenue, Money.of(row.amount, row.currency));
      sellers.set(row.seller_id, seller);
    }
    return [...sellers.values()].map((row) => ({
      ...row,
      revenue: serializeTotals(row.revenue),
    }));
  }

  async customerAnalytics(query: AnalyticsQueryDto, user: AnalyticsUser) {
    const range = this.range(query);
    const sellerId = this.sellerScope(query, user);
    const window = this.subOrderSql(query, user, range);
    const [newCustomers, counts] = await Promise.all([
      // For a seller, "new" means new to *her*: a first order from her inside
      // the window. The platform's sign-up count was a number about every
      // other boutique's marketing.
      sellerId
        ? this.prisma.user.count({
            where: {
              orders: {
                some: {
                  createdAt: { gte: range.start, lte: range.end },
                  sellerOrders: { some: { sellerId } },
                },
                none: {
                  createdAt: { lt: range.start },
                  sellerOrders: { some: { sellerId } },
                },
              },
            },
          })
        : this.prisma.user.count({
            where: {
              role: UserRole.CUSTOMER,
              createdAt: { gte: range.start, lte: range.end },
            },
          }),
      // One row of counts per report, and one row of spend per currency —
      // guest checkouts have no user id and are left out of per-customer
      // metrics rather than bucketed under a fake key.
      this.prisma.$queryRaw<Array<{ active: number; repeat: number }>>`
        WITH per_customer AS (
          SELECT o.user_id, count(DISTINCT so.order_id) AS orders
            FROM seller_orders so
            JOIN orders o ON o.id = so.order_id
           WHERE ${window} AND o.user_id IS NOT NULL
           GROUP BY o.user_id
        )
        SELECT count(*)::int AS active,
               count(*) FILTER (WHERE orders > 1)::int AS repeat
          FROM per_customer`,
    ]);
    const spend = await this.prisma.$queryRaw<
      Array<{ currency: Currency; amount: Prisma.Decimal }>
    >`
      SELECT so.currency::text AS currency, sum(so.items_subtotal) AS amount
        FROM seller_orders so
        JOIN orders o ON o.id = so.order_id
       WHERE ${window} AND o.user_id IS NOT NULL
         AND so.status::text IN ${sqlStatuses(revenueStatuses)}
       GROUP BY so.currency`;

    const active = counts[0]?.active ?? 0;
    const repeat = counts[0]?.repeat ?? 0;
    return {
      active_customers: active,
      new_customers: newCustomers,
      repeat_customers: repeat,
      repeat_rate: active === 0 ? 0 : this.round((repeat / active) * 100),
      average_customer_value: [...totalsFrom(spend).values()].map((total) =>
        total.dividedBy(Math.max(active, 1)).roundForCurrency().toJSON(),
      ),
    };
  }

  async conversion(query: AnalyticsQueryDto, user: AnalyticsUser) {
    const range = this.range(query);
    const sellerId = this.sellerScope(query, user);
    const events = await this.eventCounts(range, sellerId, query.product_id);
    const productViews = events.get(AnalyticsEventType.PRODUCT_VIEW) ?? 0;
    const carts = events.get(AnalyticsEventType.CART_ADD) ?? 0;
    const checkouts = events.get(AnalyticsEventType.CHECKOUT_START) ?? 0;
    const orders = events.get(AnalyticsEventType.ORDER_PLACED) ?? 0;
    return {
      product_views: productViews,
      cart_adds: carts,
      checkout_starts: checkouts,
      orders,
      view_to_cart_rate: this.rate(carts, productViews),
      cart_to_checkout_rate: this.rate(checkouts, carts),
      checkout_to_order_rate: this.rate(orders, checkouts),
      overall_conversion_rate: this.rate(orders, productViews),
    };
  }

  async funnel(query: AnalyticsQueryDto, user: AnalyticsUser) {
    const conversion = await this.conversion(query, user);
    return [
      { step: 'Product view', count: conversion.product_views },
      { step: 'Add to cart', count: conversion.cart_adds },
      { step: 'Checkout start', count: conversion.checkout_starts },
      { step: 'Order placed', count: conversion.orders },
    ];
  }

  async retention(query: AnalyticsQueryDto, user: AnalyticsUser) {
    const range = this.range(query);
    // A customer is retained at N days when any of her orders in the window
    // came N days or more after her first one there — which is her last order
    // less her first.
    const [row] = await this.prisma.$queryRaw<
      Array<{ customers: number; retained_7: number; retained_30: number }>
    >`
      WITH spans AS (
        SELECT o.user_id, max(o.created_at) - min(o.created_at) AS span
          FROM orders o
         WHERE ${this.orderSql(query, user, range)} AND o.user_id IS NOT NULL
         GROUP BY o.user_id
      )
      SELECT count(*)::int AS customers,
             count(*) FILTER (WHERE span >= interval '7 days')::int AS retained_7,
             count(*) FILTER (WHERE span >= interval '30 days')::int AS retained_30
        FROM spans`;
    const customers = row?.customers ?? 0;
    const retained7 = row?.retained_7 ?? 0;
    const retained30 = row?.retained_30 ?? 0;
    return {
      customers,
      retained_7d: retained7,
      retained_30d: retained30,
      retention_7d_rate: this.rate(retained7, customers),
      retention_30d_rate: this.rate(retained30, customers),
    };
  }

  async cohorts(query: AnalyticsQueryDto, user: AnalyticsUser) {
    const range = this.range(query);
    const sellerId = this.sellerScope(query, user);
    // A cohort is the platform month a customer joined in. Her orders in the
    // window are counted against it; a seller's cohorts are her own customers,
    // not every sign-up.
    const rows = await this.prisma.$queryRaw<
      Array<{ cohort: string; customers: number; orders: number }>
    >`
      WITH members AS (
        SELECT u.id,
               to_char((u.created_at AT TIME ZONE 'UTC') AT TIME ZONE ${PLATFORM_TIMEZONE}, 'YYYY-MM') AS cohort
          FROM users u
         WHERE u.role = 'CUSTOMER'
           AND u.created_at >= ${range.start} AND u.created_at <= ${range.end}
           ${
             sellerId
               ? Prisma.sql`AND EXISTS (SELECT 1 FROM orders mo
                                          JOIN seller_orders ms ON ms.order_id = mo.id
                                         WHERE mo.user_id = u.id AND ms.seller_id = ${sellerId}::uuid)`
               : Prisma.empty
           }
      ),
      sizes AS (
        SELECT cohort, count(*)::int AS customers FROM members GROUP BY cohort
      ),
      placed AS (
        SELECT m.cohort, count(*)::int AS orders
          FROM orders o
          JOIN members m ON m.id = o.user_id
         WHERE ${this.orderSql(query, user, range)}
         GROUP BY m.cohort
      )
      SELECT s.cohort, s.customers, COALESCE(p.orders, 0)::int AS orders
        FROM sizes s
        LEFT JOIN placed p ON p.cohort = s.cohort
       ORDER BY s.cohort`;
    return rows.map((row) => ({
      cohort: row.cohort,
      customers: row.customers,
      orders: row.orders,
      orders_per_customer: this.round(row.orders / Math.max(row.customers, 1)),
    }));
  }

  async realtime(user: AnalyticsUser) {
    // "Today" is the day a woman in Damascus is living, not the server's.
    const today = startOfPlatformDay();
    const isSeller = user.role === UserRole.SELLER;
    const [orders, revenue, onlineUsers, activeCarts] = await Promise.all([
      this.prisma.order.count({
        where: {
          createdAt: { gte: today },
          ...(isSeller ? { sellerOrders: { some: { sellerId: user.id } } } : {}),
        },
      }),
      this.prisma.sellerOrder.groupBy({
        by: ['currency'],
        where: {
          createdAt: { gte: today },
          status: { in: revenueStatuses },
          ...(isSeller ? { sellerId: user.id } : {}),
        },
        _sum: { itemsSubtotal: true },
      }),
      this.prisma.userPresence.count({ where: { status: 'ONLINE' } }),
      // Baskets holding *her* listings, for a seller — the platform's total
      // was every boutique's demand reported as hers.
      this.prisma.cartItem.count({
        where: {
          updatedAt: { gte: today },
          ...(isSeller ? { offer: { sellerId: user.id } } : {}),
        },
      }),
    ]);
    return {
      today_orders: orders,
      today_revenue: revenue.map((row) =>
        Money.of(row._sum.itemsSubtotal ?? 0, row.currency).toJSON(),
      ),
      online_users: onlineUsers,
      active_carts: activeCarts,
      refreshed_at: new Date().toISOString(),
    };
  }

  async export(query: AnalyticsExportQueryDto, user: AnalyticsUser) {
    const dashboard = await this.dashboard(query, user);
    await this.prisma.analyticsExport.create({
      data: {
        requestedBy: user.id,
        format: query.format,
        reportType: query.report_type,
        filters: query as unknown as Prisma.InputJsonValue,
      },
    });

    if (query.format === AnalyticsExportFormat.JSON) {
      return {
        filename: 'reem-analytics.json',
        contentType: 'application/json',
        buffer: Buffer.from(JSON.stringify(dashboard, null, 2)),
      };
    }
    if (
      query.format === AnalyticsExportFormat.EXCEL ||
      query.format === AnalyticsExportFormat.CSV
    ) {
      const csv = query.format === AnalyticsExportFormat.CSV;
      const rows = this.dashboardRows(dashboard);
      const text = rows
        .map((row) =>
          row.map((cell) => (csv ? csvCell(cell) : tsvCell(cell))).join(csv ? ',' : '\t'),
        )
        .join('\r\n');
      return {
        filename: csv ? 'reem-analytics.csv' : 'reem-analytics.xls',
        contentType: csv
          ? 'text/csv; charset=utf-8'
          : 'application/vnd.ms-excel; charset=utf-8',
        // The byte-order mark is what makes Excel read the file as UTF-8.
        // Without it every Arabic product title opened as mojibake.
        buffer: Buffer.concat([
          Buffer.from([0xef, 0xbb, 0xbf]),
          Buffer.from(text, 'utf8'),
        ]),
      };
    }
    return {
      filename: 'reem-analytics.pdf',
      contentType: 'application/pdf',
      buffer: this.simplePdf(this.dashboardLines(dashboard)),
    };
  }

  /** The sub-orders a report reads: the window, her parcels, the product. */
  private subOrderWhere(
    query: AnalyticsQueryDto,
    user: AnalyticsUser,
    range: DateRange,
  ): Prisma.SellerOrderWhereInput {
    const sellerId = this.sellerScope(query, user);
    return {
      createdAt: { gte: range.start, lte: range.end },
      ...(sellerId ? { sellerId } : {}),
      ...(query.product_id
        ? { items: { some: { productId: query.product_id } } }
        : {}),
    };
  }

  /** `subOrderWhere` as SQL, over `seller_orders so`. */
  private subOrderSql(
    query: AnalyticsQueryDto,
    user: AnalyticsUser,
    range: DateRange,
  ): Prisma.Sql {
    const sellerId = this.sellerScope(query, user);
    return Prisma.sql`so.created_at >= ${range.start} AND so.created_at <= ${range.end}
      ${sellerId ? Prisma.sql`AND so.seller_id = ${sellerId}::uuid` : Prisma.empty}
      ${
        query.product_id
          ? Prisma.sql`AND EXISTS (SELECT 1 FROM order_items pi
                                    WHERE pi.seller_order_id = so.id
                                      AND pi.product_id = ${query.product_id}::uuid)`
          : Prisma.empty
      }`;
  }

  /** The orders a report reads, over `orders o`: the window, and at least one
   *  parcel that is hers and holds the product, when either is asked for. */
  private orderSql(
    query: AnalyticsQueryDto,
    user: AnalyticsUser,
    range: DateRange,
  ): Prisma.Sql {
    const sellerId = this.sellerScope(query, user);
    const scoped = Boolean(sellerId || query.product_id);
    return Prisma.sql`o.created_at >= ${range.start} AND o.created_at <= ${range.end}
      ${
        scoped
          ? Prisma.sql`AND EXISTS (
              SELECT 1 FROM seller_orders os
               WHERE os.order_id = o.id
                 ${sellerId ? Prisma.sql`AND os.seller_id = ${sellerId}::uuid` : Prisma.empty}
                 ${
                   query.product_id
                     ? Prisma.sql`AND EXISTS (SELECT 1 FROM order_items oi
                                               WHERE oi.seller_order_id = os.id
                                                 AND oi.product_id = ${query.product_id}::uuid)`
                     : Prisma.empty
                 })`
          : Prisma.empty
      }`;
  }

  private sellerScope(query: AnalyticsQueryDto, user: AnalyticsUser) {
    if (user.role === UserRole.SELLER) return user.id;
    return query.seller_id;
  }

  private range(query: AnalyticsQueryDto): DateRange {
    const end = query.end_date ? new Date(query.end_date) : new Date();
    const start = query.start_date
      ? new Date(query.start_date)
      : new Date(end.getTime() - 30 * 86400_000);
    if (Number.isNaN(start.getTime()) || Number.isNaN(end.getTime())) {
      throw new BadRequestException('Invalid analytics date range');
    }
    if (start > end) {
      throw new BadRequestException('start_date must be before end_date');
    }
    if (end.getTime() - start.getTime() > MAX_RANGE_DAYS * 86400_000) {
      throw new BadRequestException(
        `A report covers at most ${MAX_RANGE_DAYS} days`,
      );
    }
    return { start, end };
  }

  private async eventCounts(
    range: DateRange,
    sellerId?: string,
    productId?: string,
  ) {
    const rows = await this.prisma.analyticsEvent.groupBy({
      by: ['type'],
      where: {
        occurredAt: { gte: range.start, lte: range.end },
        ...(productId ? { productId } : {}),
        // A product view is a fact about a product, not about one seller —
        // several boutiques can list the same dress — so it is written with
        // no seller and attributed here, to every seller with an offer on it.
        // Filtering on `seller_id` alone showed every seller zero views.
        ...(sellerId
          ? {
              OR: [
                { sellerId },
                { sellerId: null, product: { offers: { some: { sellerId } } } },
              ],
            }
          : {}),
      },
      _count: { _all: true },
    });
    return new Map(rows.map((row) => [row.type, row._count._all]));
  }

  private rate(numerator: number, denominator: number) {
    return denominator === 0 ? 0 : this.round((numerator / denominator) * 100);
  }

  private round(value: number) {
    return Math.round(value * 100) / 100;
  }

  /**
   * The PDF's lines. The PDF uses a standard font, which has no Arabic glyphs,
   * so a title it cannot draw is named by its id instead of being printed as
   * question marks — the spreadsheet exports carry the real titles.
   */
  private dashboardLines(dashboard: Awaited<ReturnType<AnalyticsService['dashboard']>>) {
    const latin = (text: string, fallback: string) =>
      /^[\x20-\x7e\xa0-\xff]*$/.test(text) ? text : fallback;
    return [
      'Ohara Analytics Report',
      `Range: ${dashboard.range.start.slice(0, 10)} to ${dashboard.range.end.slice(0, 10)}`,
      `Orders: ${dashboard.sales.total_orders} (paid ${dashboard.sales.paid_orders})`,
      `Gross revenue: ${formatTotals(dashboard.revenue.gross_revenue)}`,
      `Refunds: ${formatTotals(dashboard.revenue.refunds)}`,
      `Net revenue: ${formatTotals(dashboard.revenue.net_revenue)}`,
      `Average order value: ${formatTotals(dashboard.sales.average_order_value)}`,
      `Active customers: ${dashboard.customers.active_customers}`,
      `Repeat rate: ${dashboard.customers.repeat_rate}%`,
      `Overall conversion: ${dashboard.conversion.overall_conversion_rate}%`,
      `7 day retention: ${dashboard.retention.retention_7d_rate}%`,
      `Online users: ${dashboard.realtime.online_users}`,
      '',
      'Top products',
      ...dashboard.product_performance
        .slice(0, 20)
        .map(
          (row) =>
            `${latin(row.title, `Product ${row.product_id.slice(0, 8)}`)}: ${row.units} units / ${formatTotals(row.revenue)}`,
        ),
    ];
  }

  private dashboardRows(
    dashboard: Awaited<ReturnType<AnalyticsService['dashboard']>>,
  ): string[][] {
    return [
      ['Metric', 'Value'],
      ['From', dashboard.range.start],
      ['To', dashboard.range.end],
      ['Orders', String(dashboard.sales.total_orders)],
      ['Paid orders', String(dashboard.sales.paid_orders)],
      ['Gross revenue', formatTotals(dashboard.revenue.gross_revenue)],
      ['Refunds', formatTotals(dashboard.revenue.refunds)],
      ['Cancelled', formatTotals(dashboard.revenue.cancelled)],
      ['Net revenue', formatTotals(dashboard.revenue.net_revenue)],
      ['Average order value', formatTotals(dashboard.sales.average_order_value)],
      ['Active customers', String(dashboard.customers.active_customers)],
      ['New customers', String(dashboard.customers.new_customers)],
      ['Repeat rate', `${dashboard.customers.repeat_rate}%`],
      ['Conversion', `${dashboard.conversion.overall_conversion_rate}%`],
      ['7d retention', `${dashboard.retention.retention_7d_rate}%`],
      [],
      ['Date', 'Orders', 'Revenue'],
      ...dashboard.sales.series.map((row) => [
        row.date,
        String(row.orders),
        formatTotals(row.revenue),
      ]),
      [],
      ['Funnel step', 'Count'],
      ...dashboard.funnel.map((row) => [row.step, String(row.count)]),
      [],
      ['Product', 'Units', 'Revenue'],
      ...dashboard.product_performance.map((row) => [
        row.title,
        String(row.units),
        formatTotals(row.revenue),
      ]),
      [],
      ['Seller', 'Units', 'Revenue'],
      ...dashboard.seller_performance.map((row) => [
        row.seller,
        String(row.units),
        formatTotals(row.revenue),
      ]),
    ];
  }

  private simplePdf(lines: string[]) {
    const escaped = lines
      .flatMap((line, index) => [
        `BT /F1 11 Tf 50 ${760 - index * 18} Td (${this.escapePdf(line)}) Tj ET`,
      ])
      .join('\n');
    const objects = [
      '1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj',
      '2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj',
      '3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >> endobj',
      '4 0 obj << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> endobj',
      `5 0 obj << /Length ${Buffer.byteLength(escaped)} >> stream\n${escaped}\nendstream endobj`,
    ];
    let body = '%PDF-1.4\n';
    const offsets = [0];
    for (const object of objects) {
      offsets.push(Buffer.byteLength(body));
      body += `${object}\n`;
    }
    const xrefOffset = Buffer.byteLength(body);
    body += `xref\n0 ${objects.length + 1}\n`;
    body += '0000000000 65535 f \n';
    for (const offset of offsets.slice(1)) {
      body += `${offset.toString().padStart(10, '0')} 00000 n \n`;
    }
    body += `trailer << /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n${xrefOffset}\n%%EOF`;
    return Buffer.from(body, 'utf8');
  }

  private escapePdf(value: string) {
    return value.replace(/\\/g, '\\\\').replace(/\(/g, '\\(').replace(/\)/g, '\\)');
  }
}
