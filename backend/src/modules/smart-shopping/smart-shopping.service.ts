import {
  Injectable,
  Logger,
  NotFoundException,
} from '@nestjs/common';
import {
  AffinityKind,
  NotificationCategory,
  NotificationChannel,
  NotificationType,
  OfferStatus,
  Prisma,
  SellerOrderStatus,
} from '@prisma/client';
import { categorySubtreeIds } from '../../common/catalog/category-subtree';
import {
  PRODUCT_CARD_INCLUDE,
  PURCHASABLE_PRODUCT_WHERE,
} from '../../common/catalog/product-include';
import { serializeProduct } from '../../common/serializers';
import { PrismaService } from '../../prisma/prisma.service';
import { NotificationsService } from '../notifications/notifications.service';

/** «خلص عندكِ؟» — the departments whose pieces run out and are bought again. */
export const CONSUMABLE_ROOTS = ['beauty'] as const;
/** Days after delivery the reminder goes out: a bottle lasts about this long. */
export const REPLENISH_AFTER_DAYS = 45;
/** Past this the moment has gone; a late reminder is noise. */
export const REPLENISH_UNTIL_DAYS = 75;

/**
 * Two small things that make the next purchase easier. (Reordering a past
 * order already lives in `OrdersService.reorder`.)
 *
 *  - **«أكملي الإطلالة»** — what goes with this piece: the commerce graph's
 *    complements and bought-together pairs first, then what was actually
 *    bought in the same orders (computed live, so it works even while the
 *    nightly graph job is off), then the same boutique's best sellers in
 *    other departments. Never the same department: a second dress is not the
 *    rest of the look.
 *  - **«خلص عندكِ؟»** — one reminder, about six weeks after a beauty product
 *    was delivered, unless she has already bought it again.
 */
@Injectable()
export class SmartShoppingService {
  private readonly logger = new Logger(SmartShoppingService.name);

  constructor(
    private readonly prisma: PrismaService,
    private readonly notifications: NotificationsService,
  ) {}

  async completeTheLook(productId: string, limit = 8) {
    const product = await this.prisma.product.findUnique({
      where: { id: productId },
      select: {
        id: true,
        categoryId: true,
        offers: { select: { sellerId: true }, where: { status: OfferStatus.ACTIVE } },
      },
    });
    if (!product) throw new NotFoundException('Product not found');
    const take = Math.min(Math.max(limit, 1), 20);
    const exclude = new Set<string>([productId]);
    const ids: string[] = [];
    const add = (candidates: string[]) => {
      for (const id of candidates) {
        if (ids.length >= take * 2) break;
        if (!exclude.has(id)) {
          exclude.add(id);
          ids.push(id);
        }
      }
    };

    // 1. The graph, when the nightly job has built it.
    const affinities = await this.prisma.productAffinity.findMany({
      where: {
        productId,
        kind: { in: [AffinityKind.COMPLEMENT, AffinityKind.BOUGHT_TOGETHER] },
      },
      orderBy: { score: 'desc' },
      take: take * 2,
      select: { relatedId: true },
    });
    add(affinities.map((row) => row.relatedId));

    // 2. What was bought in the same orders, in the last six months.
    if (ids.length < take) {
      const rows = await this.prisma.$queryRaw<{ product_id: string }[]>`
        SELECT other.product_id, COUNT(*) AS together
          FROM order_items mine
          JOIN seller_orders so_m ON so_m.id = mine.seller_order_id
          JOIN seller_orders so_o ON so_o.order_id = so_m.order_id
          JOIN order_items other ON other.seller_order_id = so_o.id
         WHERE mine.product_id = ${productId}::uuid
           AND other.product_id IS NOT NULL
           AND other.product_id <> ${productId}::uuid
           AND so_m.created_at > now() - interval '180 days'
         GROUP BY other.product_id
         ORDER BY together DESC
         LIMIT ${take * 2}`;
      add(rows.map((row) => row.product_id));
    }

    // 3. The same boutique's best sellers elsewhere in her shop.
    const sellerIds = [...new Set(product.offers.map((offer) => offer.sellerId))];
    if (ids.length < take && sellerIds.length) {
      const rows = await this.prisma.product.findMany({
        where: {
          ...PURCHASABLE_PRODUCT_WHERE,
          id: { notIn: [...exclude] },
          categoryId: { not: product.categoryId },
          offers: { some: { sellerId: { in: sellerIds }, status: OfferStatus.ACTIVE } },
        },
        orderBy: { ordersCount: 'desc' },
        take: take * 2,
        select: { id: true },
      });
      add(rows.map((row) => row.id));
    }

    if (ids.length === 0) return { products: [] };
    const products = await this.prisma.product.findMany({
      where: {
        ...PURCHASABLE_PRODUCT_WHERE,
        id: { in: ids },
        categoryId: { not: product.categoryId },
      },
      include: PRODUCT_CARD_INCLUDE,
    });
    const order = new Map(ids.map((id, index) => [id, index]));
    return {
      products: products
        .sort((a, b) => (order.get(a.id) ?? 0) - (order.get(b.id) ?? 0))
        .slice(0, take)
        .map((row) => serializeProduct(row as never)),
    };
  }

  /** «خلص عندكِ؟» — the daily sweep. */
  async sendReplenishReminders(now = new Date()): Promise<number> {
    const roots = (
      await Promise.all(
        CONSUMABLE_ROOTS.map((slug) => categorySubtreeIds(this.prisma, slug)),
      )
    ).flat();
    if (roots.length === 0) return 0;
    const day = 86_400_000;
    const items = await this.prisma.orderItem.findMany({
      where: {
        replenishRemindedAt: null,
        productId: { not: null },
        product: { categoryId: { in: roots } },
        sellerOrder: {
          status: SellerOrderStatus.DELIVERED,
          deliveredAt: {
            lte: new Date(now.getTime() - REPLENISH_AFTER_DAYS * day),
            gte: new Date(now.getTime() - REPLENISH_UNTIL_DAYS * day),
          },
          order: { userId: { not: null } },
        },
      },
      include: {
        sellerOrder: { select: { deliveredAt: true, order: { select: { userId: true } } } },
      },
      take: 500,
    });

    let sent = 0;
    for (const item of items) {
      const userId = item.sellerOrder.order.userId!;
      const claimed = await this.prisma.orderItem.updateMany({
        where: { id: item.id, replenishRemindedAt: null },
        data: { replenishRemindedAt: now },
      });
      if (claimed.count === 0) continue;
      // Already bought again since: nothing to remind her of.
      const again = await this.prisma.orderItem.count({
        where: {
          productId: item.productId,
          id: { not: item.id },
          sellerOrder: {
            createdAt: { gt: item.sellerOrder.deliveredAt! },
            order: { userId },
          },
        } satisfies Prisma.OrderItemWhereInput,
      });
      if (again > 0) continue;
      try {
        await this.notifications.dispatch(userId, {
          user_ids: [userId],
          channels: [NotificationChannel.IN_APP, NotificationChannel.PUSH],
          type: NotificationType.promo,
          title: 'خلص عندكِ؟',
          body: `«${item.titleSnapshot}» — اطلبيه من جديد بضغطة.`,
          payload: { product_id: item.productId },
          // A shopping nudge, however welcome: quiet hours and the opt-out apply.
          category: NotificationCategory.MARKETING,
        });
        sent += 1;
      } catch (error) {
        this.logger.warn(`Replenish reminder failed: ${(error as Error).message}`);
      }
    }
    return sent;
  }
}
