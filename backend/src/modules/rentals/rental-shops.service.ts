import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import {
  Prisma,
  RentalBookingStatus,
  RentalShopStatus,
  ReviewStatus,
  UserRole,
} from '@prisma/client';
import { ConfigService } from '@nestjs/config';
import { PrismaService } from '../../prisma/prisma.service';
import { ExchangeRateService } from '../pricing/exchange-rate.service';
import { MediaService } from '../media/media.service';
import { Money } from '../../common/money';
import { buildMeta } from '../../common/dto/pagination.dto';
import { AuthUser } from '../../common/decorators/current-user.decorator';
import { searchKey } from '../search/arabic';
import {
  AdminRentalShopQueryDto,
  AdminRentalShopStatusDto,
  CreateRentalClosureDto,
  MediaItemDto,
  RentalItemQueryDto,
  RentalShopQueryDto,
  ReplyToRentalReviewDto,
  SetRentalShopMediaDto,
  UpsertRentalItemDto,
  UpsertRentalShopDto,
} from './dto/rentals.dto';
import {
  LIVE_RENTAL_STATUSES,
  serializeRentalItem,
  serializeRentalItemCard,
  serializeRentalReview,
  serializeRentalShop,
  serializeRentalShopCard,
} from './rentals.serializer';
import { addDays, parseDate, todayLocal } from './rental-dates';

const ITEM_PAGE_INCLUDE = {
  media: { orderBy: { sortOrder: 'asc' as const }, take: 1 },
  variants: { orderBy: { sortOrder: 'asc' as const } },
  shop: true,
} satisfies Prisma.RentalItemInclude;

/**
 * A rental shop: the directory, its page, its wardrobe, and its owner's
 * management of all three. Bookings live in `RentalBookingsService`, where the
 * one invariant is.
 *
 * ## Who may own one
 *
 * A SELLER — the vetted account a boutique or a salon belongs to. A shop can be
 * built while her application is pending; it goes live only once approved.
 * One shop per account in this release, for the reason salons are one: a
 * second branch is a second calendar and a staff model this does not have.
 */
@Injectable()
export class RentalShopsService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly rates: ExchangeRateService,
    private readonly media: MediaService,
    private readonly config: ConfigService,
  ) {}

  /** The shop's wall-clock offset; see `config.rentals.utcOffsetMinutes`. */
  get offsetMinutes(): number {
    return this.config.get<number>('rentals.utcOffsetMinutes') ?? 180;
  }

  // ── The directory ────────────────────────────────────────────────────────

  async list(query: RentalShopQueryDto) {
    const and: Prisma.RentalShopWhereInput[] = [{ status: RentalShopStatus.ACTIVE }];
    if (query.governorate) and.push({ governorate: query.governorate });
    if (query.city) and.push({ city: query.city });
    if (query.delivers) and.push({ delivers: true });
    if (query.min_rating !== undefined) and.push({ rating: { gte: query.min_rating } });
    if (query.category) {
      and.push({ items: { some: { isActive: true, category: query.category } } });
    }
    if (query.q?.trim()) {
      const term = query.q.trim();
      const folded = searchKey(term);
      and.push({
        OR: [
          { name: { contains: term, mode: 'insensitive' } },
          { tagline: { contains: term, mode: 'insensitive' } },
          { city: { contains: term, mode: 'insensitive' } },
          { governorate: { contains: term, mode: 'insensitive' } },
          { items: { some: { isActive: true, title: { contains: term, mode: 'insensitive' } } } },
          ...(folded && folded !== term.toLowerCase()
            ? [{ name: { contains: folded, mode: 'insensitive' as const } }]
            : []),
        ],
      });
    }
    const where: Prisma.RentalShopWhereInput = { AND: and };
    const [rows, total] = await Promise.all([
      this.prisma.rentalShop.findMany({
        where,
        orderBy: this.shopOrder(query.sort),
        skip: query.skip,
        take: query.limit,
      }),
      this.prisma.rentalShop.count({ where }),
    ]);
    return {
      data: rows.map(serializeRentalShopCard),
      pagination: buildMeta(query.page, query.limit, total, rows.length),
    };
  }

  /**
   * Pieces across every live shop. With a date range, only pieces that have a
   * unit of the asked size — or of any size — free for every day of it: a
   * grid of dresses she cannot have on Thursday is a grid of disappointments.
   */
  async listItems(query: RentalItemQueryDto) {
    const and: Prisma.RentalItemWhereInput[] = [
      { isActive: true, shop: { status: RentalShopStatus.ACTIVE } },
      { variants: { some: { isActive: true, quantity: { gt: 0 } } } },
    ];
    if (query.category) and.push({ category: query.category });
    if (query.shop_id) and.push({ shopId: query.shop_id });
    if (query.governorate) and.push({ shop: { governorate: query.governorate } });
    if (query.city) and.push({ shop: { city: query.city } });
    if (query.size) {
      and.push({
        variants: {
          some: {
            isActive: true,
            quantity: { gt: 0 },
            size: { equals: query.size.trim(), mode: 'insensitive' },
          },
        },
      });
    }
    if (query.min_price !== undefined || query.max_price !== undefined) {
      and.push({
        priceSyp: {
          ...(query.min_price !== undefined ? { gte: query.min_price } : {}),
          ...(query.max_price !== undefined ? { lte: query.max_price } : {}),
        },
      });
    }
    if (query.q?.trim()) {
      const term = query.q.trim();
      and.push({
        OR: [
          { title: { contains: term, mode: 'insensitive' } },
          { description: { contains: term, mode: 'insensitive' } },
          { designer: { contains: term, mode: 'insensitive' } },
          { color: { contains: term, mode: 'insensitive' } },
          { shop: { name: { contains: term, mode: 'insensitive' } } },
        ],
      });
    }

    if (query.start_date || query.end_date) {
      const start = query.start_date ? parseDate(query.start_date) : null;
      const end = query.end_date ? parseDate(query.end_date) : null;
      if (!start || !end || end < start) {
        throw new BadRequestException('Give both dates, the return on or after the pickup');
      }
      const free = await this.variantsFreeFor(start, end, query.size);
      and.push({ id: { in: [...free] } });
    }

    const where: Prisma.RentalItemWhereInput = { AND: and };
    const [rows, total] = await Promise.all([
      this.prisma.rentalItem.findMany({
        where,
        orderBy: this.itemOrder(query.sort),
        skip: query.skip,
        take: query.limit,
        include: ITEM_PAGE_INCLUDE,
      }),
      this.prisma.rentalItem.count({ where }),
    ]);
    return {
      data: rows.map(serializeRentalItemCard),
      pagination: buildMeta(query.page, query.limit, total, rows.length),
    };
  }

  /**
   * Item ids with at least one size free for the whole of `[start, end]`.
   *
   * One query for the candidate sizes and one for the bookings touching the
   * range, then a count per size in memory: the range is held per booking from
   * pickup to `blockedUntil`, and a size is free when fewer live bookings
   * overlap it than the shop owns. This is a *filter*, read without a lock —
   * the booking re-checks under one.
   */
  private async variantsFreeFor(start: Date, end: Date, size?: string) {
    const variants = await this.prisma.rentalItemVariant.findMany({
      where: {
        isActive: true,
        quantity: { gt: 0 },
        item: { isActive: true, shop: { status: RentalShopStatus.ACTIVE } },
        ...(size ? { size: { equals: size.trim(), mode: 'insensitive' } } : {}),
      },
      select: { id: true, itemId: true, quantity: true },
    });
    if (variants.length === 0) return new Set<string>();
    const held = await this.prisma.rentalBooking.groupBy({
      by: ['variantId'],
      where: {
        variantId: { in: variants.map((variant) => variant.id) },
        status: { in: LIVE_RENTAL_STATUSES },
        startDate: { lte: end },
        blockedUntil: { gte: start },
      },
      _count: { _all: true },
    });
    // A count of overlapping bookings is an upper bound on the units busy on
    // any one day, so "count < quantity" never offers a piece that is taken —
    // it may, at worst, hide one that two short bookings share. The calendar
    // on the piece's own page is exact.
    const busy = new Map(held.map((row) => [row.variantId, row._count._all]));
    const items = new Set<string>();
    for (const variant of variants) {
      if ((busy.get(variant.id) ?? 0) < variant.quantity) items.add(variant.itemId);
    }
    return items;
  }

  async categories() {
    const rows = await this.prisma.rentalItem.groupBy({
      by: ['category'],
      where: { isActive: true, shop: { status: RentalShopStatus.ACTIVE } },
      _count: { _all: true },
    });
    const counts = new Map(rows.map((row) => [row.category, row._count._all]));
    return {
      categories: RENTAL_CATEGORIES.map((category) => ({
        key: category,
        items_count: counts.get(category) ?? 0,
      })),
    };
  }

  async areas() {
    const rows = await this.prisma.rentalShop.groupBy({
      by: ['governorate', 'city'],
      where: { status: RentalShopStatus.ACTIVE },
      _count: { _all: true },
      orderBy: { _count: { governorate: 'desc' } },
    });
    return {
      areas: rows.map((row) => ({
        governorate: row.governorate,
        city: row.city,
        shops_count: row._count._all,
      })),
    };
  }

  /** A shop's page. Its owner sees it in any state; everybody else, live only. */
  async detail(idOrSlug: string, viewerId?: string) {
    const shop = await this.prisma.rentalShop.findFirst({
      where: isUuid(idOrSlug) ? { id: idOrSlug } : { slug: idOrSlug },
      include: {
        owner: true,
        media: { orderBy: { sortOrder: 'asc' } },
        closures: {
          where: { date: { gte: new Date(Date.now() - 86_400_000) } },
          orderBy: { date: 'asc' },
        },
        items: {
          where: { isActive: true },
          orderBy: [{ sortOrder: 'asc' }, { createdAt: 'desc' }],
          include: {
            media: { orderBy: { sortOrder: 'asc' }, take: 1 },
            variants: { orderBy: { sortOrder: 'asc' } },
          },
        },
      },
    });
    if (!shop) throw new NotFoundException('Shop not found');
    if (shop.status !== RentalShopStatus.ACTIVE && shop.ownerId !== viewerId) {
      throw new NotFoundException('Shop not found');
    }
    return serializeRentalShop(shop);
  }

  async item(itemId: string, viewerId?: string) {
    const item = await this.prisma.rentalItem.findUnique({
      where: { id: itemId },
      include: {
        media: { orderBy: { sortOrder: 'asc' } },
        variants: { orderBy: { sortOrder: 'asc' } },
        shop: true,
      },
    });
    if (!item) throw new NotFoundException('Piece not found');
    const isOwner = item.shop.ownerId === viewerId;
    if (!isOwner && (!item.isActive || item.shop.status !== RentalShopStatus.ACTIVE)) {
      throw new NotFoundException('Piece not found');
    }
    // A shopper sees the sizes she can rent; the owner sees the whole grid.
    const visible = isOwner
      ? item
      : { ...item, variants: item.variants.filter((variant) => variant.isActive) };
    const fit = await this.prisma.rentalReview.groupBy({
      by: ['fit'],
      where: { itemId, status: ReviewStatus.APPROVED, fit: { not: null } },
      _count: { _all: true },
    });
    return {
      ...serializeRentalItem(visible),
      shop: serializeRentalShop({ ...item.shop }),
      /// «المقاس»: how the size ran for the women who wore it.
      fit_summary: Object.fromEntries(fit.map((row) => [row.fit, row._count._all])),
    };
  }

  async reviews(shopId: string, page: number, limit: number, itemId?: string) {
    const where: Prisma.RentalReviewWhereInput = {
      shopId,
      status: ReviewStatus.APPROVED,
      ...(itemId ? { itemId } : {}),
    };
    const [rows, total] = await Promise.all([
      this.prisma.rentalReview.findMany({
        where,
        orderBy: { createdAt: 'desc' },
        skip: (page - 1) * limit,
        take: limit,
        include: { user: true },
      }),
      this.prisma.rentalReview.count({ where }),
    ]);
    return {
      data: rows.map(serializeRentalReview),
      pagination: buildMeta(page, limit, total, rows.length),
    };
  }

  // ── Owning one ───────────────────────────────────────────────────────────

  async mine(ownerId: string) {
    const shop = await this.prisma.rentalShop.findFirst({
      where: { ownerId },
      include: {
        owner: true,
        media: { orderBy: { sortOrder: 'asc' } },
        closures: { orderBy: { date: 'asc' } },
      },
    });
    return shop ? serializeRentalShop(shop) : null;
  }

  async upsert(user: AuthUser, dto: UpsertRentalShopDto) {
    this.assertMayOwn(user);
    const existing = await this.prisma.rentalShop.findFirst({
      where: { ownerId: user.id },
      select: { id: true, logoUrl: true, coverUrl: true, status: true },
    });

    // `undefined` keeps what is there; an empty string clears it.
    const logoUrl =
      dto.logo_url === undefined ? existing?.logoUrl ?? null : dto.logo_url.trim() || null;
    const coverUrl =
      dto.cover_url === undefined ? existing?.coverUrl ?? null : dto.cover_url.trim() || null;
    const optional = (value: string | undefined) =>
      value === undefined ? undefined : value.trim() || null;
    await this.media.assertOwnUploads(
      user.id,
      [logoUrl, coverUrl],
      [existing?.logoUrl, existing?.coverUrl].filter((url): url is string => Boolean(url)),
    );

    const min = dto.min_rental_days;
    const max = dto.max_rental_days;
    if (min !== undefined && max !== undefined && min > max) {
      throw new BadRequestException('The shortest rental cannot be longer than the longest');
    }
    if (dto.opens_at && dto.closes_at && dto.closes_at <= dto.opens_at) {
      throw new BadRequestException('The counter closes before it opens');
    }
    if (dto.closed_weekdays && new Set(dto.closed_weekdays).size >= 7) {
      throw new BadRequestException('A shop has to open on at least one day');
    }

    if (dto.status === RentalShopStatus.ACTIVE && existing?.status !== RentalShopStatus.ACTIVE) {
      await this.assertMayPublish(user);
    }

    const data: Prisma.RentalShopUncheckedUpdateInput = {
      name: dto.name.trim(),
      tagline: optional(dto.tagline),
      about: optional(dto.about),
      governorate: dto.governorate.trim(),
      city: dto.city.trim(),
      district: optional(dto.district),
      addressLine: dto.address_line.trim(),
      landmark: optional(dto.landmark),
      latitude: dto.latitude,
      longitude: dto.longitude,
      phone: optional(dto.phone),
      whatsapp: optional(dto.whatsapp),
      logoUrl,
      coverUrl,
      ...(dto.closed_weekdays ? { closedWeekdays: [...new Set(dto.closed_weekdays)].sort() } : {}),
      ...(dto.opens_at ? { opensAt: dto.opens_at } : {}),
      ...(dto.closes_at ? { closesAt: dto.closes_at } : {}),
      ...(dto.lead_days === undefined ? {} : { leadDays: dto.lead_days }),
      ...(dto.horizon_days === undefined ? {} : { horizonDays: dto.horizon_days }),
      ...(min === undefined ? {} : { minRentalDays: min }),
      ...(max === undefined ? {} : { maxRentalDays: max }),
      ...(dto.cleaning_buffer_days === undefined
        ? {}
        : { cleaningBufferDays: dto.cleaning_buffer_days }),
      ...(dto.cancellation_hours === undefined
        ? {}
        : { cancellationHours: dto.cancellation_hours }),
      ...(dto.instant_booking === undefined ? {} : { instantBooking: dto.instant_booking }),
      ...(dto.delivers === undefined ? {} : { delivers: dto.delivers }),
      ...(dto.delivery_fee === undefined
        ? {}
        : { deliveryFee: new Prisma.Decimal(dto.delivery_fee) }),
      ...(dto.offers_alterations === undefined
        ? {}
        : { offersAlterations: dto.offers_alterations }),
      ...(dto.rental_terms === undefined ? {} : { rentalTerms: dto.rental_terms.trim() || null }),
      ...(dto.currency === undefined ? {} : { currency: dto.currency }),
      // SUSPENDED is the operator's word, and a suspended shop keeps it.
      ...((dto.status === RentalShopStatus.DRAFT || dto.status === RentalShopStatus.ACTIVE) &&
      existing?.status !== RentalShopStatus.SUSPENDED
        ? { status: dto.status }
        : {}),
    };

    if (existing) {
      const merged = await this.prisma.rentalShop.update({ where: { id: existing.id }, data });
      if (merged.minRentalDays > merged.maxRentalDays) {
        await this.prisma.rentalShop.update({
          where: { id: existing.id },
          data: { maxRentalDays: merged.minRentalDays },
        });
      }
    } else {
      await this.prisma.$transaction(async (tx) => {
        await tx.rentalShop.create({
          data: {
            ...(data as Prisma.RentalShopUncheckedCreateInput),
            ownerId: user.id,
            slug: await this.uniqueSlug(tx, dto.name),
            status: (data.status as RentalShopStatus | undefined) ?? RentalShopStatus.DRAFT,
          },
        });
      });
    }
    await this.media.markAttached(user.id, [logoUrl, coverUrl]);
    return this.mine(user.id);
  }

  async setShopMedia(user: AuthUser, dto: SetRentalShopMediaDto) {
    const shop = await this.requireOwned(user);
    const current = await this.prisma.rentalShopMedia.findMany({
      where: { shopId: shop.id },
      select: { url: true },
    });
    const rows = await this.mediaRows(user, dto.items, current.map((row) => row.url));
    await this.prisma.$transaction(async (tx) => {
      await tx.rentalShopMedia.deleteMany({ where: { shopId: shop.id } });
      if (rows.length) {
        await tx.rentalShopMedia.createMany({
          data: rows.map((row) => ({ ...row, shopId: shop.id })),
        });
      }
    });
    await this.media.markAttached(user.id, rows.map((row) => row.url));
    return this.mine(user.id);
  }

  /** Her whole wardrobe, any state, for the workspace. */
  async ownItems(user: AuthUser) {
    const shop = await this.requireOwned(user);
    const items = await this.prisma.rentalItem.findMany({
      where: { shopId: shop.id },
      orderBy: [{ isActive: 'desc' }, { sortOrder: 'asc' }, { createdAt: 'desc' }],
      include: {
        media: { orderBy: { sortOrder: 'asc' } },
        variants: { orderBy: { sortOrder: 'asc' } },
      },
    });
    return { data: items.map(serializeRentalItem) };
  }

  /**
   * Create or edit a piece, its size grid and its gallery, as one write.
   *
   * Sizes are matched by id, then by label. A size left out of an edit is
   * *retired* — `isActive: false` — never deleted, because a booking points at
   * it with `RESTRICT`: a woman's Thursday does not vanish because the shop
   * tidied its size chart on Tuesday. Lowering a quantity below what is
   * already promised for some future day is refused for the same reason.
   */
  async upsertItem(user: AuthUser, itemId: string | null, dto: UpsertRentalItemDto) {
    const shop = await this.requireOwned(user);

    let current: { id: string; media: { url: string }[] } | null = null;
    if (itemId) {
      current = await this.prisma.rentalItem.findFirst({
        where: { id: itemId, shopId: shop.id },
        select: { id: true, media: { select: { url: true } } },
      });
      if (!current) throw new NotFoundException('Piece not found');
    }

    const labels = dto.variants.map((variant) => variant.size.trim().toLowerCase());
    if (new Set(labels).size !== labels.length) {
      throw new BadRequestException('The same size is listed twice');
    }
    const currency = shop.currency;
    const price = new Prisma.Decimal(dto.price);
    const priceSyp = (await this.rates.toSyp(Money.of(price, currency))).toPrisma();

    const mediaRows =
      dto.media === undefined
        ? null
        : await this.mediaRows(user, dto.media, current?.media.map((row) => row.url) ?? []);

    const data = {
      title: dto.title.trim(),
      description: dto.description?.trim() || null,
      category: dto.category,
      color: dto.color?.trim() || null,
      designer: dto.designer?.trim() || null,
      material: dto.material?.trim() || null,
      includes: dto.includes?.trim() || null,
      price,
      priceSyp,
      currency,
      basePeriodDays: dto.base_period_days ?? 3,
      extraDayPrice:
        dto.extra_day_price === undefined || dto.extra_day_price === null
          ? null
          : new Prisma.Decimal(dto.extra_day_price),
      deposit: new Prisma.Decimal(dto.deposit ?? 0),
      lateFeePerDay:
        dto.late_fee_per_day === undefined || dto.late_fee_per_day === null
          ? null
          : new Prisma.Decimal(dto.late_fee_per_day),
      retailValue:
        dto.retail_value === undefined || dto.retail_value === null
          ? null
          : new Prisma.Decimal(dto.retail_value),
      sizeNotes: dto.size_notes?.trim() || null,
      careNotes: dto.care_notes?.trim() || null,
      isActive: dto.is_active ?? true,
      sortOrder: dto.sort_order ?? 0,
    };

    const today = todayLocal(new Date(), this.offsetMinutes);
    const saved = await this.prisma.$transaction(async (tx) => {
      const item = current
        ? await tx.rentalItem.update({ where: { id: current.id }, data })
        : await tx.rentalItem.create({ data: { ...data, shopId: shop.id } });

      const existing = await tx.rentalItemVariant.findMany({ where: { itemId: item.id } });
      const byId = new Map(existing.map((variant) => [variant.id, variant]));
      const byLabel = new Map(existing.map((variant) => [variant.size.toLowerCase(), variant]));
      const kept = new Set<string>();

      for (const [index, variant] of dto.variants.entries()) {
        const match =
          (variant.id ? byId.get(variant.id) : undefined) ??
          byLabel.get(variant.size.trim().toLowerCase());
        if (variant.id && !byId.has(variant.id)) {
          throw new BadRequestException('A size on this piece was not found');
        }
        const fields = {
          size: variant.size.trim(),
          quantity: variant.quantity,
          bustCm: variant.bust_cm ?? null,
          waistCm: variant.waist_cm ?? null,
          hipsCm: variant.hips_cm ?? null,
          lengthCm: variant.length_cm ?? null,
          isActive: variant.is_active ?? true,
          sortOrder: index,
        };
        if (match) {
          // Lock the size, then make sure no future day already has more
          // promises than the new quantity — or the shop just oversold.
          await tx.$queryRaw`SELECT id FROM rental_item_variants WHERE id = ${match.id}::uuid FOR UPDATE`;
          const effective = fields.isActive ? fields.quantity : 0;
          if (effective < match.quantity) {
            const peak = await this.peakCommitment(tx, match.id, today);
            if (peak > effective) {
              throw new ConflictException({
                code: 'RENTAL_SIZE_COMMITTED',
                message: `المقاس ${match.size} محجوز لـ ${peak} — ما فيكِ تنزّليه لـ ${effective}`,
              });
            }
          }
          await tx.rentalItemVariant.update({ where: { id: match.id }, data: fields });
          kept.add(match.id);
        } else {
          const created = await tx.rentalItemVariant.create({
            data: { ...fields, itemId: item.id },
          });
          kept.add(created.id);
        }
      }

      for (const variant of existing) {
        if (kept.has(variant.id) || !variant.isActive) continue;
        await tx.$queryRaw`SELECT id FROM rental_item_variants WHERE id = ${variant.id}::uuid FOR UPDATE`;
        const peak = await this.peakCommitment(tx, variant.id, today);
        if (peak > 0) {
          throw new ConflictException({
            code: 'RENTAL_SIZE_COMMITTED',
            message: `المقاس ${variant.size} عليه حجوزات قادمة — ما فيكِ تشيليه`,
          });
        }
        await tx.rentalItemVariant.update({ where: { id: variant.id }, data: { isActive: false } });
      }

      if (mediaRows) {
        await tx.rentalItemMedia.deleteMany({ where: { itemId: item.id } });
        if (mediaRows.length) {
          await tx.rentalItemMedia.createMany({
            data: mediaRows.map((row) => ({ ...row, itemId: item.id })),
          });
        }
      }

      await this.refreshShopRollups(tx, shop.id);
      return item;
    });

    if (mediaRows) await this.media.markAttached(user.id, mediaRows.map((row) => row.url));
    const full = await this.prisma.rentalItem.findUniqueOrThrow({
      where: { id: saved.id },
      include: {
        media: { orderBy: { sortOrder: 'asc' } },
        variants: { orderBy: { sortOrder: 'asc' } },
      },
    });
    return serializeRentalItem(full);
  }

  /** Off the rail, not out of the database: bookings point at it. */
  async deactivateItem(user: AuthUser, itemId: string) {
    const shop = await this.requireOwned(user);
    const item = await this.prisma.rentalItem.findFirst({
      where: { id: itemId, shopId: shop.id },
      select: { id: true },
    });
    if (!item) throw new NotFoundException('Piece not found');
    await this.prisma.$transaction(async (tx) => {
      await tx.rentalItem.update({ where: { id: item.id }, data: { isActive: false } });
      await this.refreshShopRollups(tx, shop.id);
    });
    // Existing bookings stand. Taking a dress off the rail must not cancel a
    // bride's Thursday; the shop cancels by hand if it truly cannot lend it.
    const upcoming = await this.prisma.rentalBooking.count({
      where: {
        itemId: item.id,
        status: { in: [RentalBookingStatus.REQUESTED, RentalBookingStatus.CONFIRMED] },
      },
    });
    return { id: item.id, is_active: false, upcoming_bookings: upcoming };
  }

  async addClosure(user: AuthUser, dto: CreateRentalClosureDto) {
    const shop = await this.requireOwned(user);
    const date = parseDate(dto.date);
    if (!date) throw new BadRequestException('Not a date');
    await this.prisma.rentalClosure.upsert({
      where: { shopId_date: { shopId: shop.id, date } },
      create: { shopId: shop.id, date, reason: dto.reason?.trim() || null },
      update: { reason: dto.reason?.trim() || null },
    });
    // A closure does not cancel anything: it stops new pickups and returns
    // being *offered* that day. Bookings already on it are listed so the shop
    // can call those women rather than discover them on the day.
    const affected = await this.prisma.rentalBooking.count({
      where: {
        shopId: shop.id,
        status: { in: LIVE_RENTAL_STATUSES },
        OR: [{ startDate: date }, { endDate: date }],
      },
    });
    return { date: dto.date, reason: dto.reason ?? null, affected_bookings: affected };
  }

  async removeClosure(user: AuthUser, date: string) {
    const shop = await this.requireOwned(user);
    const parsed = parseDate(date);
    if (!parsed) throw new BadRequestException('Not a date');
    await this.prisma.rentalClosure.deleteMany({ where: { shopId: shop.id, date: parsed } });
    return { date, removed: true };
  }

  async replyToReview(user: AuthUser, reviewId: string, dto: ReplyToRentalReviewDto) {
    const shop = await this.requireOwned(user);
    const review = await this.prisma.rentalReview.findFirst({
      where: { id: reviewId, shopId: shop.id },
      select: { id: true },
    });
    if (!review) throw new NotFoundException('Review not found');
    const updated = await this.prisma.rentalReview.update({
      where: { id: review.id },
      data: { shopReply: dto.body.trim(), shopRepliedAt: new Date() },
      include: { user: true },
    });
    return serializeRentalReview(updated);
  }

  async ownReviews(user: AuthUser, page: number, limit: number, unanswered = false) {
    const shop = await this.requireOwned(user);
    const where: Prisma.RentalReviewWhereInput = {
      shopId: shop.id,
      ...(unanswered ? { shopReply: null } : {}),
    };
    const [rows, total] = await Promise.all([
      this.prisma.rentalReview.findMany({
        where,
        orderBy: { createdAt: 'desc' },
        skip: (page - 1) * limit,
        take: limit,
        include: { user: true },
      }),
      this.prisma.rentalReview.count({ where }),
    ]);
    return {
      data: rows.map(serializeRentalReview),
      pagination: buildMeta(page, limit, total, rows.length),
    };
  }

  /**
   * The workspace's first screen: what needs answering, what goes out and
   * comes back today, what is late, and what is held.
   */
  async summary(user: AuthUser) {
    const shop = await this.requireOwned(user);
    const today = todayLocal(new Date(), this.offsetMinutes);
    const monthStart = new Date(Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), 1));
    const weekEnd = addDays(today, 7);

    const [
      requests,
      pickupsToday,
      returnsToday,
      overdue,
      out,
      awaitingCheck,
      upcomingWeek,
      completedMonth,
      takings,
      depositsHeld,
      unanswered,
      activeItems,
    ] = await Promise.all([
      this.prisma.rentalBooking.count({
        where: { shopId: shop.id, status: RentalBookingStatus.REQUESTED },
      }),
      this.prisma.rentalBooking.count({
        where: { shopId: shop.id, status: RentalBookingStatus.CONFIRMED, startDate: today },
      }),
      this.prisma.rentalBooking.count({
        where: { shopId: shop.id, status: RentalBookingStatus.PICKED_UP, endDate: today },
      }),
      this.prisma.rentalBooking.count({
        where: { shopId: shop.id, status: RentalBookingStatus.PICKED_UP, endDate: { lt: today } },
      }),
      this.prisma.rentalBooking.count({
        where: { shopId: shop.id, status: RentalBookingStatus.PICKED_UP },
      }),
      this.prisma.rentalBooking.count({
        where: { shopId: shop.id, status: RentalBookingStatus.RETURNED },
      }),
      this.prisma.rentalBooking.count({
        where: {
          shopId: shop.id,
          status: RentalBookingStatus.CONFIRMED,
          startDate: { gte: today, lt: weekEnd },
        },
      }),
      this.prisma.rentalBooking.count({
        where: {
          shopId: shop.id,
          status: RentalBookingStatus.COMPLETED,
          completedAt: { gte: monthStart },
        },
      }),
      this.prisma.rentalBooking.groupBy({
        by: ['currency'],
        where: {
          shopId: shop.id,
          status: RentalBookingStatus.COMPLETED,
          completedAt: { gte: monthStart },
        },
        _sum: { rentalPrice: true, deliveryFee: true, lateFee: true, depositDeduction: true },
      }),
      this.prisma.rentalBooking.groupBy({
        by: ['currency'],
        where: {
          shopId: shop.id,
          status: { in: [RentalBookingStatus.PICKED_UP, RentalBookingStatus.RETURNED] },
        },
        _sum: { deposit: true },
      }),
      this.prisma.rentalReview.count({
        where: { shopId: shop.id, shopReply: null, status: ReviewStatus.APPROVED },
      }),
      this.prisma.rentalItem.count({ where: { shopId: shop.id, isActive: true } }),
    ]);

    return {
      shop_id: shop.id,
      status: shop.status,
      rating: shop.rating,
      reviews_count: shop.reviewsCount,
      items_count: activeItems,
      requests_waiting: requests,
      pickups_today: pickupsToday,
      returns_today: returnsToday,
      overdue,
      out_now: out,
      awaiting_check: awaitingCheck,
      pickups_this_week: upcomingWeek,
      completed_this_month: completedMonth,
      /// Recorded, not collected here: what the completed rentals of this
      /// month came to at the counter, per currency.
      earned_this_month: takings.map((row) =>
        Money.of(
          (row._sum.rentalPrice ?? new Prisma.Decimal(0))
            .add(row._sum.deliveryFee ?? 0)
            .add(row._sum.lateFee ?? 0)
            .add(row._sum.depositDeduction ?? 0),
          row.currency,
        ).toJSON(),
      ),
      /// Deposits she is holding right now and will owe back at check-in.
      deposits_held: depositsHeld.map((row) =>
        Money.of(row._sum.deposit ?? 0, row.currency).toJSON(),
      ),
      unanswered_reviews: unanswered,
      checklist: {
        has_items: activeItems > 0,
        has_photo: Boolean(shop.logoUrl || shop.coverUrl),
        has_terms: Boolean(shop.rentalTerms?.trim()),
        is_live: shop.status === RentalShopStatus.ACTIVE,
      },
      today: today.toISOString().slice(0, 10),
    };
  }

  // ── Staff ────────────────────────────────────────────────────────────────

  async listAsStaff(query: AdminRentalShopQueryDto) {
    const where: Prisma.RentalShopWhereInput = {
      ...(query.status ? { status: query.status } : {}),
      ...(query.q?.trim() ? { name: { contains: query.q.trim(), mode: 'insensitive' } } : {}),
    };
    const [rows, total] = await Promise.all([
      this.prisma.rentalShop.findMany({
        where,
        orderBy: { createdAt: 'desc' },
        skip: query.skip,
        take: query.limit,
      }),
      this.prisma.rentalShop.count({ where }),
    ]);
    return {
      data: rows.map(serializeRentalShopCard),
      pagination: buildMeta(query.page, query.limit, total, rows.length),
    };
  }

  async setStatusAsStaff(shopId: string, dto: AdminRentalShopStatusDto) {
    const shop = await this.prisma.rentalShop.findUnique({ where: { id: shopId } });
    if (!shop) throw new NotFoundException('Shop not found');
    if (shop.status === dto.status) {
      throw new ConflictException(`The shop is already ${dto.status}`);
    }
    const updated = await this.prisma.rentalShop.update({
      where: { id: shopId },
      data: { status: dto.status },
    });
    return serializeRentalShopCard(updated);
  }

  // ── Helpers ──────────────────────────────────────────────────────────────

  async requireOwned(user: AuthUser) {
    const shop = await this.prisma.rentalShop.findFirst({ where: { ownerId: user.id } });
    if (!shop) throw new NotFoundException('You do not have a rental shop yet');
    return shop;
  }

  /**
   * The most units of one size promised on any single day from `from` on.
   *
   * Counted day by day across the live bookings, because "how many bookings
   * touch the future" over-counts two that never meet. The range examined is
   * bounded by the bookings themselves, so this is a handful of rows.
   */
  private async peakCommitment(
    tx: Prisma.TransactionClient,
    variantId: string,
    from: Date,
  ): Promise<number> {
    const bookings = await tx.rentalBooking.findMany({
      where: {
        variantId,
        status: { in: LIVE_RENTAL_STATUSES },
        blockedUntil: { gte: from },
      },
      select: { startDate: true, blockedUntil: true },
    });
    if (bookings.length <= 1) return bookings.length;
    // A sweep over start/end events: +1 at a start, −1 the day after an end.
    const events: [number, number][] = [];
    for (const booking of bookings) {
      const start = Math.max(booking.startDate.getTime(), from.getTime());
      events.push([start, 1]);
      events.push([addDays(booking.blockedUntil, 1).getTime(), -1]);
    }
    events.sort((a, b) => a[0] - b[0] || a[1] - b[1]);
    let open = 0;
    let peak = 0;
    for (const [, delta] of events) {
      open += delta;
      peak = Math.max(peak, open);
    }
    return peak;
  }

  private async mediaRows(user: AuthUser, items: MediaItemDto[], keep: string[]) {
    const urls = items.map((item) => item.url.trim());
    if (new Set(urls).size !== urls.length) {
      throw new BadRequestException('The same photograph is listed twice');
    }
    await this.media.assertOwnUploads(user.id, urls, keep);
    const hashes = await this.media.blurHashesFor(urls, user.id);
    return items.map((item, index) => ({
      url: item.url.trim(),
      type: item.type ?? ('image' as const),
      blurHash: hashes.get(item.url.trim()) ?? null,
      sortOrder: index,
    }));
  }

  private async refreshShopRollups(tx: Prisma.TransactionClient, shopId: string) {
    const stats = await tx.rentalItem.aggregate({
      where: { shopId, isActive: true },
      _count: { _all: true },
      _min: { priceSyp: true },
    });
    await tx.rentalShop.update({
      where: { id: shopId },
      data: { itemsCount: stats._count._all, minPriceSyp: stats._min.priceSyp },
    });
  }

  private assertMayOwn(user: AuthUser) {
    const allowed: UserRole[] = [
      UserRole.SELLER,
      UserRole.ADMIN,
      UserRole.SUPER_ADMIN,
      UserRole.OPERATIONS_ADMIN,
    ];
    if (!allowed.includes(user.role)) {
      throw new ForbiddenException('Apply as a business on Ohara before opening a rental shop');
    }
  }

  private async assertMayPublish(user: AuthUser) {
    if (user.role !== UserRole.SELLER) return;
    const owner = await this.prisma.user.findUnique({
      where: { id: user.id },
      select: { sellerVerifiedAt: true },
    });
    if (!owner?.sellerVerifiedAt) {
      throw new ForbiddenException({
        code: 'BUSINESS_NOT_VERIFIED',
        message: 'بتقدري تنشري محلّكِ بعد ما نوافق على طلبكِ',
      });
    }
  }

  private shopOrder(sort?: string): Prisma.RentalShopOrderByWithRelationInput[] {
    switch (sort) {
      case 'reviews':
        return [{ reviewsCount: 'desc' }, { rating: 'desc' }];
      case 'newest':
        return [{ createdAt: 'desc' }];
      case 'price_asc':
        return [{ minPriceSyp: { sort: 'asc', nulls: 'last' } }, { rating: 'desc' }];
      case 'price_desc':
        return [{ minPriceSyp: { sort: 'desc', nulls: 'last' } }, { rating: 'desc' }];
      default:
        return [{ isFeatured: 'desc' }, { rating: 'desc' }, { reviewsCount: 'desc' }];
    }
  }

  private itemOrder(sort?: string): Prisma.RentalItemOrderByWithRelationInput[] {
    switch (sort) {
      case 'newest':
        return [{ createdAt: 'desc' }];
      case 'price_asc':
        return [{ priceSyp: { sort: 'asc', nulls: 'last' } }, { createdAt: 'desc' }];
      case 'price_desc':
        return [{ priceSyp: { sort: 'desc', nulls: 'last' } }, { createdAt: 'desc' }];
      case 'rating':
        return [{ rating: 'desc' }, { reviewsCount: 'desc' }];
      default:
        return [{ bookingsCount: 'desc' }, { rating: 'desc' }, { createdAt: 'desc' }];
    }
  }

  private async uniqueSlug(tx: Prisma.TransactionClient, name: string): Promise<string> {
    const base =
      searchKey(name)
        .replace(/[^a-z0-9]+/g, '-')
        .replace(/^-+|-+$/g, '')
        .slice(0, 40) || 'rental';
    for (let attempt = 0; attempt < 50; attempt += 1) {
      const candidate = attempt === 0 ? base : `${base}-${attempt + 1}`;
      const clash = await tx.rentalShop.findUnique({ where: { slug: candidate }, select: { id: true } });
      if (!clash) return candidate;
    }
    return `${base}-${Date.now().toString(36)}`;
  }
}

export const RENTAL_CATEGORIES = [
  'WEDDING_DRESS',
  'EVENING_DRESS',
  'ENGAGEMENT_DRESS',
  'TRADITIONAL',
  'ABAYA',
  'KIDS',
  'ACCESSORIES',
  'JEWELRY',
  'BAGS',
  'SHOES',
  'OTHER',
] as const;

function isUuid(value: string): boolean {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
}
