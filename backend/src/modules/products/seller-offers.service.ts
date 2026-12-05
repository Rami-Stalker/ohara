import {
  BadRequestException,
  ConflictException,
  Injectable,
  NotFoundException,
  Optional,
} from '@nestjs/common';
import { Currency, OfferStatus, Prisma } from '@prisma/client';
import { PrismaService } from '../../prisma/prisma.service';
import { AuthUser } from '../../common/decorators/current-user.decorator';
import { assertCanManage } from '../../common/authz';
import { buildMeta } from '../../common/dto/pagination.dto';
import { OFFER_INCLUDE } from '../../common/catalog/product-include';
import { Money } from '../../common/money';
import { serializeOffer, serializeProduct } from '../../common/serializers';
import { PRODUCT_CARD_INCLUDE } from '../../common/catalog/product-include';
import { CatalogRollupService } from './catalog-rollup.service';
import { PriceWatchService } from '../price-watch/price-watch.service';
import { FavoritesService } from '../favorites/favorites.service';
import {
  AdjustOfferStockDto,
  BulkOfferUpdateDto,
  CreateOfferDto,
  OfferVariantPriceDto,
  UpdateOfferDto,
} from './dto/offer.dto';
import { SellerProductQueryDto } from './dto/seller-product-query.dto';

const Decimal = Prisma.Decimal;

/**
 * A seller's listings.
 *
 * This is the layer the old `SellerProductsService` conflated with the catalog:
 * a seller does not own a product, they own an *offer* on one. Price, stock,
 * currency, handling time and return policy all live here, which is what lets
 * several sellers list the same item at different prices (Q23/Q27 P2).
 */
@Injectable()
export class SellerOffersService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly rollup: CatalogRollupService,
    private readonly favorites: FavoritesService,
    @Optional() private readonly priceWatch?: PriceWatchService,
  ) {}

  async create(user: AuthUser, dto: CreateOfferDto) {
    const product = await this.prisma.product.findUnique({
      where: { id: dto.product_id },
      select: { id: true },
    });
    if (!product) throw new NotFoundException('Product not found');

    const existing = await this.prisma.sellerOffer.findUnique({
      where: { productId_sellerId: { productId: dto.product_id, sellerId: user.id } },
      select: { id: true },
    });
    if (existing) {
      throw new ConflictException(
        'You already list this product — edit your existing offer instead',
      );
    }

    // «إعدادات الشحن»: a listing that names no preparation time takes the
    // shop's default rather than a flat day.
    const handlingDays =
      dto.handling_days ??
      (
        await this.prisma.sellerStoreSettings.findUnique({
          where: { sellerId: user.id },
          select: { defaultHandlingDays: true },
        })
      )?.defaultHandlingDays;

    const offer = await this.prisma.$transaction(async (tx) => {
      const created = await tx.sellerOffer.create({
        data: {
          product: { connect: { id: dto.product_id } },
          seller: { connect: { id: user.id } },
          ...this.priceData({ ...dto, handling_days: handlingDays }),
          variants: dto.variants?.length
            ? { create: await this.variantRows(tx, dto.product_id, dto.variants) }
            : undefined,
        },
        include: OFFER_INCLUDE,
      });
      await this.rollup.refreshAndSync(dto.product_id, tx);
      return created;
    });

    return serializeOffer(offer);
  }

  async update(user: AuthUser, offerId: string, dto: UpdateOfferDto) {
    const current = await this.ownedOrThrow(user, offerId);
    this.assertPricing({
      price: dto.price !== undefined ? this.decimal(dto.price, 'price') : current.price,
      compareAt:
        dto.compare_at_price === undefined
          ? current.compareAtPrice
          : dto.compare_at_price === null
            ? null
            : this.decimal(dto.compare_at_price, 'compare_at_price'),
      wholesale:
        dto.wholesale_price !== undefined
          ? this.decimal(dto.wholesale_price, 'wholesale_price')
          : current.wholesalePrice,
      minQty: dto.min_order_qty ?? current.minOrderQty,
      maxQty: dto.max_order_qty !== undefined ? dto.max_order_qty : current.maxOrderQty,
    });

    const data: Prisma.SellerOfferUpdateInput = {
      ...(dto.currency !== undefined && { currency: dto.currency }),
      ...(dto.price !== undefined && { price: this.decimal(dto.price, 'price') }),
      // Null ends a sale: the crossed-out price goes away.
      ...(dto.compare_at_price !== undefined && {
        compareAtPrice:
          dto.compare_at_price === null
            ? null
            : this.decimal(dto.compare_at_price, 'compare_at_price'),
      }),
      ...(dto.wholesale_price !== undefined && {
        wholesalePrice: this.decimal(dto.wholesale_price, 'wholesale_price'),
      }),
      ...(dto.wholesale_min_qty !== undefined && {
        wholesaleMinQty: dto.wholesale_min_qty,
      }),
      ...(dto.stock !== undefined && { stock: dto.stock }),
      ...(dto.min_order_qty !== undefined && { minOrderQty: dto.min_order_qty }),
      ...(dto.max_order_qty !== undefined && { maxOrderQty: dto.max_order_qty }),
      ...(dto.sku !== undefined && { sku: dto.sku }),
      ...(dto.handling_days !== undefined && { handlingDays: dto.handling_days }),
      ...(dto.is_made_to_order !== undefined && {
        isMadeToOrder: dto.is_made_to_order,
      }),
      ...(dto.requires_deposit !== undefined && {
        requiresDeposit: dto.requires_deposit,
      }),
      ...(dto.accepts_returns !== undefined && {
        acceptsReturns: dto.accepts_returns,
      }),
      ...(dto.status !== undefined && { status: dto.status }),
    };

    const offer = await this.prisma.$transaction(async (tx) => {
      if (dto.variants?.length) {
        await tx.sellerOfferVariant.deleteMany({ where: { offerId } });
        await tx.sellerOfferVariant.createMany({
          data: (
            await this.variantRows(tx, current.productId, dto.variants)
          ).map((row) => ({ ...row, offerId })),
        });
      }
      const updated = await tx.sellerOffer.update({
        where: { id: offerId },
        data: this.withDerivedStatus(data, current.status, dto.stock),
        include: OFFER_INCLUDE,
      });
      await this.rollup.refreshAndSync(current.productId, tx);
      return updated;
    });

    await this.notifyWatchers(current, offer);
    return serializeOffer(offer);
  }

  async adjustStock(user: AuthUser, offerId: string, dto: AdjustOfferStockDto) {
    const current = await this.ownedOrThrow(user, offerId);

    if (dto.variant_id) {
      const variantRow = await this.prisma.sellerOfferVariant.findUnique({
        where: { offerId_variantId: { offerId, variantId: dto.variant_id } },
      });
      if (!variantRow) throw new NotFoundException('Variant is not on this offer');
      await this.prisma.$executeRaw`
        UPDATE "seller_offer_variants"
           SET "stock" = GREATEST(0, "stock" + ${dto.delta})
         WHERE "id" = ${variantRow.id}::uuid`;
    }

    // Adjusted in the database, against the stock as it is at that instant.
    // This used to write back `current.stock + delta` from a read taken a
    // moment earlier, so a sale the checkout claimed in between — itself an
    // atomic decrement — was overwritten, and the same unit sold twice.
    const offer = await this.prisma.$transaction(async (tx) => {
      const [{ stock: newStock }] = await tx.$queryRaw<{ stock: number }[]>`
        UPDATE "seller_offers"
           SET "stock" = GREATEST(0, "stock" + ${dto.delta})
         WHERE "id" = ${offerId}::uuid
        RETURNING "stock"`;
      const updated = await tx.sellerOffer.update({
        where: { id: offerId },
        data: this.withDerivedStatus({}, current.status, newStock),
        include: OFFER_INCLUDE,
      });
      await this.rollup.refreshAndSync(current.productId, tx);
      return updated;
    });

    if (current.stock === 0 && offer.stock > 0) {
      await this.favorites.notifyBackInStock(current.productId);
    }
    return serializeOffer(offer);
  }

  /**
   * One change across many listings — «زيدي الأسعار ١٠٪», «ضيفي ٥ قطع لكل
   * هدول» — in a single transaction: every listing changes, or none does.
   *
   * The same rules hold as for a single edit. A price change scales the
   * variant overrides and the wholesale price with it, so wholesale stays
   * under retail. A raise that reaches the crossed-out "was" price ends that
   * sale rather than leaving a discount that is not one. Stock moves through
   * the same atomic `GREATEST(0, stock + delta)` as a restock.
   */
  async bulkUpdate(user: AuthUser, dto: BulkOfferUpdateDto) {
    const percent = dto.price_percent ?? 0;
    const delta = dto.stock_delta ?? 0;
    if (percent === 0 && delta === 0) {
      throw new BadRequestException({
        code: 'BULK_NOTHING_TO_CHANGE',
        message: 'اختاري تغيير بالسعر أو بالمخزون',
      });
    }

    const current = await this.prisma.sellerOffer.findMany({
      where: { id: { in: dto.offer_ids } },
      include: { variants: true },
    });
    if (current.length !== dto.offer_ids.length) {
      throw new NotFoundException('Offer not found');
    }
    for (const offer of current) {
      assertCanManage(offer.sellerId, user);
      if (offer.status === OfferStatus.ARCHIVED) {
        throw new BadRequestException({
          code: 'BULK_ARCHIVED_OFFER',
          message: 'في عرض محذوف بين اللي اخترتيهن',
        });
      }
    }

    const factor = new Decimal(100).plus(percent).div(100);
    let clearedCompareAt = 0;

    const updated = await this.prisma.$transaction(async (tx) => {
      const rows = [];
      for (const offer of current) {
        const data: Prisma.SellerOfferUpdateInput = {};
        if (percent !== 0) {
          const price = roundFor(offer.price.mul(factor), offer.currency);
          const wholesale = offer.wholesalePrice
            ? roundFor(offer.wholesalePrice.mul(factor), offer.currency)
            : null;
          const keepsSale =
            offer.compareAtPrice !== null && offer.compareAtPrice.gt(price);
          if (offer.compareAtPrice !== null && !keepsSale) clearedCompareAt++;
          this.assertPricing({
            price,
            compareAt: keepsSale ? offer.compareAtPrice : null,
            // A rounded wholesale that meets retail on a tiny price is dropped
            // by the same rule a single edit would refuse it with.
            wholesale: wholesale && wholesale.lt(price) ? wholesale : null,
            minQty: offer.minOrderQty,
            maxQty: offer.maxOrderQty,
          });
          data.price = price;
          if (!keepsSale) data.compareAtPrice = null;
          if (offer.wholesalePrice) {
            data.wholesalePrice = wholesale && wholesale.lt(price) ? wholesale : null;
            if (!(wholesale && wholesale.lt(price))) data.wholesaleMinQty = null;
          }
          for (const variant of offer.variants) {
            if (variant.price === null) continue;
            await tx.sellerOfferVariant.update({
              where: { id: variant.id },
              data: { price: roundFor(variant.price.mul(factor), offer.currency) },
            });
          }
        }

        let nextStock: number | undefined;
        if (delta !== 0) {
          const [{ stock }] = await tx.$queryRaw<{ stock: number }[]>`
            UPDATE "seller_offers"
               SET "stock" = GREATEST(0, "stock" + ${delta})
             WHERE "id" = ${offer.id}::uuid
            RETURNING "stock"`;
          nextStock = stock;
        }

        rows.push(
          await tx.sellerOffer.update({
            where: { id: offer.id },
            data: this.withDerivedStatus(data, offer.status, nextStock),
            include: OFFER_INCLUDE,
          }),
        );
      }
      for (const productId of new Set(current.map((o) => o.productId))) {
        await this.rollup.refreshAndSync(productId, tx);
      }
      return rows;
    });

    // Watchers hear about it once the change is committed, as for one edit.
    const before = new Map(current.map((offer) => [offer.id, offer]));
    for (const offer of updated) {
      await this.notifyWatchers(before.get(offer.id)!, offer);
    }

    return {
      updated: updated.length,
      cleared_compare_at: clearedCompareAt,
      offers: updated.map((offer) => serializeOffer(offer)),
    };
  }

  async remove(user: AuthUser, offerId: string) {
    const current = await this.ownedOrThrow(user, offerId);

    // Offers are archived rather than deleted: order history snapshots point
    // back at them for dispute evidence.
    await this.prisma.$transaction(async (tx) => {
      await tx.sellerOffer.update({
        where: { id: offerId },
        data: { status: OfferStatus.ARCHIVED, isActive: false },
      });
      await this.rollup.refreshAndSync(current.productId, tx);
    });

    return { message: 'Offer archived' };
  }

  async listMine(user: AuthUser, query: SellerProductQueryDto) {
    const where: Prisma.SellerOfferWhereInput = {
      sellerId: user.id,
      ...(query.status ? { status: this.offerStatusFor(query.status) } : {}),
      ...(query.q
        ? {
            product: {
              OR: [
                { title: { contains: query.q, mode: 'insensitive' } },
                { description: { contains: query.q, mode: 'insensitive' } },
              ],
            },
          }
        : {}),
    };

    const [offers, total] = await Promise.all([
      this.prisma.sellerOffer.findMany({
        where,
        orderBy: this.orderBy(query.sort),
        skip: query.skip,
        take: query.limit,
        include: { ...OFFER_INCLUDE, product: { include: PRODUCT_CARD_INCLUDE } },
      }),
      this.prisma.sellerOffer.count({ where }),
    ]);

    return {
      data: offers.map((offer) => ({
        ...serializeOffer(offer),
        product: serializeProduct(offer.product),
      })),
      pagination: buildMeta(query.page, query.limit, total, offers.length),
    };
  }

  async getMine(user: AuthUser, offerId: string) {
    await this.ownedOrThrow(user, offerId);
    const offer = await this.prisma.sellerOffer.findUnique({
      where: { id: offerId },
      include: { ...OFFER_INCLUDE, product: { include: PRODUCT_CARD_INCLUDE } },
    });
    if (!offer) throw new NotFoundException('Offer not found');
    return {
      ...serializeOffer(offer),
      product: serializeProduct(offer.product),
    };
  }

  /** Low-stock alerts for the seller dashboard (Q69 P1). */
  async lowStock(user: AuthUser, threshold = 5) {
    const offers = await this.prisma.sellerOffer.findMany({
      where: {
        sellerId: user.id,
        status: { in: [OfferStatus.ACTIVE, OfferStatus.OUT_OF_STOCK] },
        stock: { lte: threshold },
      },
      orderBy: { stock: 'asc' },
      take: 50,
      include: { ...OFFER_INCLUDE, product: { include: PRODUCT_CARD_INCLUDE } },
    });

    return offers.map((offer) => ({
      ...serializeOffer(offer),
      product: serializeProduct(offer.product),
    }));
  }

  // ── helpers ─────────────────────────────────────────────────────────────

  private async ownedOrThrow(user: AuthUser, offerId: string) {
    const offer = await this.prisma.sellerOffer.findUnique({
      where: { id: offerId },
    });
    if (!offer) throw new NotFoundException('Offer not found');
    assertCanManage(offer.sellerId, user);
    return offer;
  }

  private priceData(
    dto: CreateOfferDto,
  ): Omit<Prisma.SellerOfferCreateInput, 'product' | 'seller' | 'variants'> {
    const price = this.decimal(dto.price, 'price');
    this.assertPricing({
      price,
      compareAt: dto.compare_at_price
        ? this.decimal(dto.compare_at_price, 'compare_at_price')
        : null,
      wholesale: dto.wholesale_price
        ? this.decimal(dto.wholesale_price, 'wholesale_price')
        : null,
      minQty: dto.min_order_qty ?? 1,
      maxQty: dto.max_order_qty ?? null,
    });
    if (dto.wholesale_price && !dto.wholesale_min_qty) {
      throw new BadRequestException(
        'A wholesale price requires a minimum wholesale quantity',
      );
    }

    return {
      currency: dto.currency,
      price,
      compareAtPrice: dto.compare_at_price
        ? this.decimal(dto.compare_at_price, 'compare_at_price')
        : null,
      wholesalePrice: dto.wholesale_price
        ? this.decimal(dto.wholesale_price, 'wholesale_price')
        : null,
      wholesaleMinQty: dto.wholesale_min_qty ?? null,
      stock: dto.stock,
      minOrderQty: dto.min_order_qty ?? 1,
      maxOrderQty: dto.max_order_qty ?? null,
      sku: dto.sku ?? null,
      handlingDays: dto.handling_days ?? 1,
      isMadeToOrder: dto.is_made_to_order ?? false,
      requiresDeposit: dto.requires_deposit ?? false,
      depositPercent: dto.deposit_percent
        ? this.decimal(dto.deposit_percent, 'deposit_percent')
        : null,
      acceptsReturns: dto.accepts_returns ?? true,
    };
  }

  /** Keeps `status` coherent with stock without the caller having to remember. */
  private withDerivedStatus(
    data: Prisma.SellerOfferUpdateInput,
    currentStatus: OfferStatus,
    nextStock: number | undefined,
  ): Prisma.SellerOfferUpdateInput {
    if (nextStock === undefined || data.status !== undefined) return data;
    if (nextStock === 0 && currentStatus === OfferStatus.ACTIVE) {
      return { ...data, status: OfferStatus.OUT_OF_STOCK };
    }
    if (nextStock > 0 && currentStatus === OfferStatus.OUT_OF_STOCK) {
      return { ...data, status: OfferStatus.ACTIVE };
    }
    return data;
  }

  private async variantRows(
    tx: Prisma.TransactionClient,
    productId: string,
    variants: OfferVariantPriceDto[],
  ) {
    const canonical = await tx.productVariant.findMany({
      where: { productId },
      select: { id: true },
    });
    const known = new Set(canonical.map((variant) => variant.id));

    return variants.map((variant) => {
      if (!known.has(variant.variant_id)) {
        throw new BadRequestException(
          `Variant ${variant.variant_id} does not belong to this product`,
        );
      }
      return {
        variantId: variant.variant_id,
        price: variant.price ? this.decimal(variant.price, 'variant price') : null,
        stock: variant.stock,
        sku: variant.sku ?? null,
      };
    });
  }

  private async notifyWatchers(
    before: { productId: string; price: Prisma.Decimal; stock: number },
    after: { price: Prisma.Decimal; stock: number },
  ) {
    if (after.price.lessThan(before.price)) {
      await this.favorites.notifyPriceDrop(
        before.productId,
        before.price,
        after.price,
      );
      // «سجل السعر» and price alerts hear of a cut at once, not at the next
      // hourly sample. A failure here must never fail the seller's edit.
      await this.priceWatch?.record([before.productId]).catch(() => undefined);
    }
    if (before.stock === 0 && after.stock > 0) {
      await this.favorites.notifyBackInStock(before.productId);
    }
  }

  private decimal(value: string, field: string): Prisma.Decimal {
    let parsed: Prisma.Decimal;
    try {
      parsed = new Decimal(value);
    } catch {
      throw new BadRequestException(`${field} is not a valid amount`);
    }
    if (!parsed.isFinite() || parsed.isNegative()) {
      throw new BadRequestException(`${field} cannot be negative`);
    }
    return parsed;
  }

  /**
   * The prices on one listing have to agree with each other, on every write.
   *
   * Only creation used to refuse a price of zero, so an edit could put any
   * listing up for nothing. And nothing compared the crossed-out "was" price
   * with the price: «كان ١٠٠ — الآن ٢٠٠» was a discount the shopper was shown.
   */
  private assertPricing(prices: {
    price: Prisma.Decimal;
    compareAt: Prisma.Decimal | null;
    wholesale: Prisma.Decimal | null;
    minQty: number;
    maxQty: number | null;
  }) {
    if (prices.price.lessThanOrEqualTo(0)) {
      throw new BadRequestException({
        code: 'PRICE_MUST_BE_POSITIVE',
        message: 'السعر لازم يكون أكبر من صفر',
      });
    }
    if (prices.compareAt && !prices.compareAt.greaterThan(prices.price)) {
      throw new BadRequestException({
        code: 'COMPARE_AT_NOT_HIGHER',
        message: 'السعر قبل الخصم لازم يكون أعلى من السعر الحالي',
      });
    }
    if (prices.wholesale && !prices.wholesale.lessThan(prices.price)) {
      throw new BadRequestException({
        code: 'WHOLESALE_NOT_LOWER',
        message: 'سعر الجملة لازم يكون أقل من سعر القطعة',
      });
    }
    if (prices.maxQty !== null && prices.maxQty < prices.minQty) {
      throw new BadRequestException({
        code: 'ORDER_QTY_RANGE',
        message: 'أكبر كمية للطلب لازم تكون أكبر من أو تساوي أقل كمية',
      });
    }
  }

  private offerStatusFor(status: string): OfferStatus | undefined {
    const upper = status.toUpperCase();
    return (OfferStatus as Record<string, OfferStatus>)[upper];
  }

  private orderBy(sort?: string): Prisma.SellerOfferOrderByWithRelationInput[] {
    switch (sort) {
      case 'oldest':
        return [{ createdAt: 'asc' }];
      case 'price_asc':
        return [{ price: 'asc' }];
      case 'price_desc':
        return [{ price: 'desc' }];
      case 'best_selling':
        return [{ product: { ordersCount: 'desc' } }];
      case 'top_rated':
        return [{ product: { rating: 'desc' } }];
      default:
        return [{ createdAt: 'desc' }];
    }
  }
}

/** Whole lira; cents for dollars. Half up, as a shopper would round it. */
function roundFor(value: Prisma.Decimal, currency: Currency): Prisma.Decimal {
  return value.toDecimalPlaces(
    currency === Currency.SYP ? 0 : 2,
    Prisma.Decimal.ROUND_HALF_UP,
  );
}
