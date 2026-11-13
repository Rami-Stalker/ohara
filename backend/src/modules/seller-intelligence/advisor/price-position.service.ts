import { Injectable } from '@nestjs/common';
import { Currency, Prisma, ProductStatus } from '@prisma/client';
import { LIVE_OFFER_WHERE } from '../../../common/catalog/product-include';
import { PrismaService } from '../../../prisma/prisma.service';

/**
 * Below the cheapest rival by at least this much, she is leaving money on the
 * table: she could raise her price and still be the cheapest on the page.
 */
const ROOM_TO_RAISE = 0.15;

/** How far under the cheapest rival a suggested raise stays. */
const SUGGESTED_UNDERCUT = 0.03;

export type PricePosition = 'cheapest' | 'above' | 'room_to_raise';

export interface PriceStanding {
  offerId: string;
  productId: string;
  title: string;
  currency: Currency;
  price: Prisma.Decimal;
  /** Other boutiques selling the same piece live right now. */
  rivals: number;
  /** How many of them are cheaper than her. */
  cheaperRivals: number;
  position: PricePosition;
  /**
   * Signed distance from the cheapest rival, in percent of that rival's price:
   * positive when she is dearer, negative when she is cheaper.
   */
  gapPercent: number;
  /** The cheapest rival price, converted into her own currency. */
  rivalLow: Prisma.Decimal;
  /**
   * For `room_to_raise`: a price still a little under the cheapest rival, in
   * her currency. Null otherwise.
   */
  suggestedPrice: Prisma.Decimal | null;
}

/**
 * «سعرك قدّام السوق» — where each of her live listings sits against the other
 * boutiques selling the same catalogue piece.
 *
 * The comparison runs on `priceSyp`, the SYP-normalised price every offer
 * ordering in the catalogue already uses, so a dollar listing is compared
 * with a lira one correctly. Figures handed back to her are converted into her
 * own currency through her own offer's rate, so she reads them in the unit she
 * prices in.
 *
 * Only prices are disclosed, never who the rivals are, and only prices any
 * customer already sees on the product page's offer list.
 */
@Injectable()
export class PricePositionService {
  constructor(private readonly prisma: PrismaService) {}

  async standings(sellerId: string, limit = 50): Promise<PriceStanding[]> {
    const mine = await this.prisma.sellerOffer.findMany({
      where: {
        sellerId,
        ...LIVE_OFFER_WHERE,
        priceSyp: { not: null },
        product: { status: ProductStatus.ACTIVE },
      },
      select: {
        id: true,
        productId: true,
        currency: true,
        price: true,
        priceSyp: true,
        product: { select: { title: true } },
      },
      take: 500,
    });
    if (mine.length === 0) return [];

    const rivals = await this.prisma.sellerOffer.findMany({
      where: {
        productId: { in: mine.map((offer) => offer.productId) },
        sellerId: { not: sellerId },
        ...LIVE_OFFER_WHERE,
        priceSyp: { not: null },
      },
      select: { productId: true, priceSyp: true },
    });
    const byProduct = new Map<string, Prisma.Decimal[]>();
    for (const rival of rivals) {
      const list = byProduct.get(rival.productId) ?? [];
      list.push(rival.priceSyp!);
      byProduct.set(rival.productId, list);
    }

    const standings: PriceStanding[] = [];
    for (const offer of mine) {
      const prices = byProduct.get(offer.productId);
      const hersSyp = offer.priceSyp!;
      if (!prices?.length || hersSyp.lte(0)) continue;

      const low = prices.reduce((a, b) => (b.lt(a) ? b : a));
      if (low.lte(0)) continue;
      const cheaper = prices.filter((p) => p.lt(hersSyp)).length;
      const gap = hersSyp.minus(low).div(low);
      // Her own rate, SYP → her currency, so every figure reads in her unit.
      const toHers = offer.price.div(hersSyp);
      const rivalLow = round(low.mul(toHers), offer.currency);

      const position: PricePosition =
        cheaper > 0 && gap.gt(0)
          ? 'above'
          : gap.lte(-ROOM_TO_RAISE)
            ? 'room_to_raise'
            : 'cheapest';
      const suggested =
        position === 'room_to_raise'
          ? round(low.mul(1 - SUGGESTED_UNDERCUT).mul(toHers), offer.currency)
          : null;

      standings.push({
        offerId: offer.id,
        productId: offer.productId,
        title: offer.product.title,
        currency: offer.currency,
        price: offer.price,
        rivals: prices.length,
        cheaperRivals: cheaper,
        position,
        gapPercent: Math.round(gap.mul(1000).toNumber()) / 10,
        rivalLow,
        // A suggestion that is not above what she already charges is no
        // suggestion at all.
        suggestedPrice:
          suggested && suggested.gt(offer.price) ? suggested : null,
      });
    }

    // What she can act on first: the dearest gaps, then the money she is
    // leaving on the table, then the listings that are already fine.
    const rank = { above: 0, room_to_raise: 1, cheapest: 2 } as const;
    standings.sort(
      (a, b) =>
        rank[a.position] - rank[b.position] ||
        Math.abs(b.gapPercent) - Math.abs(a.gapPercent),
    );
    return standings.slice(0, limit);
  }
}

/** Whole lira; cents for the rest. Rounded down so a hint never overshoots. */
function round(value: Prisma.Decimal, currency: Currency): Prisma.Decimal {
  const places = currency === Currency.SYP ? 0 : 2;
  return value.toDecimalPlaces(places, Prisma.Decimal.ROUND_DOWN);
}
