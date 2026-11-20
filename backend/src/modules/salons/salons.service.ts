import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import {
  Prisma,
  ReviewStatus,
  SalonStatus,
  SalonServiceLocation,
  UserRole,
} from '@prisma/client';
import { PrismaService } from '../../prisma/prisma.service';
import { ExchangeRateService } from '../pricing/exchange-rate.service';
import { Money } from '../../common/money';
import { buildMeta } from '../../common/dto/pagination.dto';
import { AuthUser } from '../../common/decorators/current-user.decorator';
import { searchKey } from '../search/arabic';
import { MediaService } from '../media/media.service';
import {
  AdminSalonStatusDto,
  CreateClosureDto,
  SetSalonMediaDto,
  ReplyToReviewDto,
  SalonQueryDto,
  SetWorkingHoursDto,
  UpsertSalonDto,
  UpsertSalonServiceDto,
} from './dto/salons.dto';
import {
  serializeSalon,
  serializeSalonCard,
  serializeSalonReview,
  serializeSalonService,
} from './salons.serializer';

/** The default week a new salon gets, so its calendar is never empty. */
const DEFAULT_HOURS = [
  { weekday: 0, isClosed: false, opensAt: '10:00', closesAt: '20:00' },
  { weekday: 1, isClosed: false, opensAt: '10:00', closesAt: '20:00' },
  { weekday: 2, isClosed: false, opensAt: '10:00', closesAt: '20:00' },
  { weekday: 3, isClosed: false, opensAt: '10:00', closesAt: '20:00' },
  { weekday: 4, isClosed: false, opensAt: '10:00', closesAt: '20:00' },
  { weekday: 5, isClosed: true, opensAt: '10:00', closesAt: '20:00' },
  { weekday: 6, isClosed: false, opensAt: '10:00', closesAt: '20:00' },
];

/**
 * The directory, and a salon's own management of itself.
 *
 * Appointments live next door in `AppointmentsService`: booking is the one
 * part of this feature with an invariant worth isolating, and mixing it into
 * the CRUD would bury it.
 *
 * ## Who may own a salon
 *
 * A `SELLER` — the same vetted account a boutique belongs to. There is no
 * `SALON` role, and that is the central integration decision of this feature:
 * the role enum is read by every guard, the permission matrix, the admin
 * console and the client's navigation map, and adding a value to it would
 * touch all four in order to say something SELLER already says. A woman who
 * runs a salon applies through the seller verification that exists.
 *
 * She is still a customer everywhere else. Owning a salon adds a workspace; it
 * takes nothing away.
 */
@Injectable()
export class SalonsService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly rates: ExchangeRateService,
    private readonly media: MediaService,
  ) {}

  // ── The directory ────────────────────────────────────────────────────────

  async list(query: SalonQueryDto) {
    const where = await this.directoryWhere(query);

    const [rows, total] = await Promise.all([
      this.prisma.salon.findMany({
        where,
        orderBy: this.orderFor(query.sort),
        skip: query.skip,
        take: query.limit,
        include: {
          // Only what a card prints: the live menu's prices, for «من …».
          services: {
            where: { isActive: true },
            select: { price: true, currency: true },
          },
        },
      }),
      this.prisma.salon.count({ where }),
    ]);

    return {
      data: rows.map((salon) => serializeSalonCard(salon)),
      pagination: buildMeta(query.page, query.limit, total, rows.length),
    };
  }

  /**
   * One salon's page.
   *
   * Its own owner sees it in any state — she has to be able to look at a draft
   * she is still filling in. Everybody else sees only a live one, and a
   * suspended salon is 404 to a shopper rather than a page explaining that it
   * has been suspended.
   */
  async detail(idOrSlug: string, viewerId?: string) {
    const salon = await this.prisma.salon.findFirst({
      where: this.isUuid(idOrSlug) ? { id: idOrSlug } : { slug: idOrSlug },
      include: {
        owner: true,
        media: { orderBy: { sortOrder: 'asc' } },
        services: {
          where: { isActive: true },
          orderBy: [{ sortOrder: 'asc' }, { createdAt: 'asc' }],
        },
        hours: { orderBy: { weekday: 'asc' } },
        closures: {
          where: { date: { gte: new Date(Date.now() - 86_400_000) } },
          orderBy: { date: 'asc' },
        },
      },
    });

    if (!salon) throw new NotFoundException('Salon not found');
    if (salon.status !== SalonStatus.ACTIVE && salon.ownerId !== viewerId) {
      throw new NotFoundException('Salon not found');
    }
    return serializeSalon(salon);
  }

  async reviews(salonId: string, page: number, limit: number) {
    const where = {
      salonId,
      status: ReviewStatus.APPROVED,
    } satisfies Prisma.SalonReviewWhereInput;

    const [rows, total] = await Promise.all([
      this.prisma.salonReview.findMany({
        where,
        orderBy: { createdAt: 'desc' },
        skip: (page - 1) * limit,
        take: limit,
        include: { user: true },
      }),
      this.prisma.salonReview.count({ where }),
    ]);

    return {
      data: rows.map(serializeSalonReview),
      pagination: buildMeta(page, limit, total, rows.length),
    };
  }

  /**
   * The filter sheet's vocabulary, with live counts.
   *
   * Counts rather than a bare list, because a filter that returns nothing is a
   * filter that should not have been offered — and in a young directory most
   * of them will be empty for a while.
   */
  async categories() {
    const rows = await this.prisma.salonService.groupBy({
      by: ['category'],
      where: { isActive: true, salon: { status: SalonStatus.ACTIVE } },
      _count: { _all: true },
    });
    const counts = new Map(rows.map((row) => [row.category, row._count._all]));
    return {
      categories: SALON_CATEGORIES.map((category) => ({
        key: category,
        services_count: counts.get(category) ?? 0,
      })),
    };
  }

  /** The localities the directory actually has salons in. */
  async areas() {
    const rows = await this.prisma.salon.groupBy({
      by: ['governorate', 'city'],
      where: { status: SalonStatus.ACTIVE },
      _count: { _all: true },
      orderBy: { _count: { governorate: 'desc' } },
    });
    return {
      areas: rows.map((row) => ({
        governorate: row.governorate,
        city: row.city,
        salons_count: row._count._all,
      })),
    };
  }

  // ── Owning one ───────────────────────────────────────────────────────────

  /** Her salon, or null. The workspace asks this before drawing anything. */
  async mine(ownerId: string) {
    const salon = await this.prisma.salon.findFirst({
      where: { ownerId },
      include: {
        owner: true,
        media: { orderBy: { sortOrder: 'asc' } },
        services: { orderBy: [{ sortOrder: 'asc' }, { createdAt: 'asc' }] },
        hours: { orderBy: { weekday: 'asc' } },
        closures: { orderBy: { date: 'asc' } },
      },
    });
    return salon ? serializeSalon(salon) : null;
  }

  /**
   * Create or update her salon.
   *
   * One per account in this release. A chain with three branches is a real
   * business — and it is also three calendars, three menus and a staff model
   * this feature does not have yet, so the honest answer today is one.
   */
  async upsert(user: AuthUser, dto: UpsertSalonDto) {
    this.assertMayOwn(user);

    const existing = await this.prisma.salon.findFirst({
      where: { ownerId: user.id },
      select: { id: true, logoUrl: true, coverUrl: true, status: true },
    });

    // Her own uploads only, exactly as a product gallery is: a logo that is a
    // URL on somebody else's server sees the address of every woman who opens
    // the directory, and can be swapped after the fact. The two already on
    // the record are kept, so a salon saved before this rule re-saves as is.
    // `undefined` keeps what is there; an empty string clears it.
    const logoUrl =
      dto.logo_url === undefined ? existing?.logoUrl ?? null : dto.logo_url.trim() || null;
    const coverUrl =
      dto.cover_url === undefined ? existing?.coverUrl ?? null : dto.cover_url.trim() || null;
    await this.media.assertOwnUploads(
      user.id,
      [logoUrl, coverUrl],
      [existing?.logoUrl, existing?.coverUrl].filter(
        (url): url is string => Boolean(url),
      ),
    );

    // Going live is the moment the platform starts answering for her to
    // strangers, so it waits for the same approval a boutique waits for. A
    // draft can be built — menu, hours, photographs — while she is pending.
    if (
      dto.status === SalonStatus.ACTIVE &&
      existing?.status !== SalonStatus.ACTIVE
    ) {
      await this.assertMayPublish(user);
    }

    // Optional fields follow one rule: absent means "leave it", an empty
    // string means "clear it". Treating absent as empty is how the one-tap
    // «انشري» — which sends only the name and address — used to wipe the
    // tagline, the about text, the phone numbers and both photographs.
    const optional = (value: string | undefined) =>
      value === undefined ? undefined : value.trim() || null;
    const data = {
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
      ...(dto.slot_minutes === undefined ? {} : { slotMinutes: dto.slot_minutes }),
      ...(dto.lead_minutes === undefined ? {} : { leadMinutes: dto.lead_minutes }),
      ...(dto.horizon_days === undefined ? {} : { horizonDays: dto.horizon_days }),
      ...(dto.concurrent_capacity === undefined
        ? {}
        : { concurrentCapacity: dto.concurrent_capacity }),
      ...(dto.cancellation_hours === undefined
        ? {}
        : { cancellationHours: dto.cancellation_hours }),
      ...(dto.home_service === undefined ? {} : { homeService: dto.home_service }),
      homeServiceFee:
        dto.home_service_fee === undefined
          ? undefined
          : new Prisma.Decimal(dto.home_service_fee),
      ...(dto.currency === undefined ? {} : { currency: dto.currency }),
      // SUSPENDED is an operator's word; a salon may move between DRAFT and
      // ACTIVE and nowhere else.
      ...(dto.status === SalonStatus.DRAFT || dto.status === SalonStatus.ACTIVE
        ? { status: dto.status }
        : {}),
    };

    if (existing) {
      if (existing.status === SalonStatus.SUSPENDED) {
        // Her details stay editable; her standing does not. Only staff lift a
        // suspension, so the status she sends is ignored rather than refused.
        delete (data as { status?: SalonStatus }).status;
      }
      const salon = await this.prisma.salon.update({
        where: { id: existing.id },
        data,
      });
      await this.media.markAttached(user.id, [logoUrl, coverUrl]);
      return (await this.mine(user.id)) ?? serializeSalon(salon);
    }

    const created = await this.prisma.$transaction(async (tx) => {
      const salon = await tx.salon.create({
        data: {
          ...data,
          ownerId: user.id,
          slug: await this.uniqueSlug(tx, dto.name),
          // A new salon opens as a draft. Publishing is a decision she makes
          // once the menu and the hours are real, and a directory full of
          // empty salons is worse than a small one.
          status: data.status ?? SalonStatus.DRAFT,
        },
      });
      await tx.salonWorkingHours.createMany({
        data: DEFAULT_HOURS.map((day) => ({ ...day, salonId: salon.id })),
      });
      return salon;
    });
    await this.media.markAttached(user.id, [logoUrl, coverUrl]);

    return (await this.mine(user.id)) ?? serializeSalon(created);
  }

  async upsertService(
    user: AuthUser,
    serviceId: string | null,
    dto: UpsertSalonServiceDto,
  ) {
    const salon = await this.requireOwned(user);

    // The id in the path has to be one of *her* services. Without this, any
    // salon owner could rewrite — and, through `salonId` below, take — a
    // service on another salon's menu.
    let current: { imageUrl: string | null } | null = null;
    if (serviceId) {
      current = await this.prisma.salonService.findFirst({
        where: { id: serviceId, salonId: salon.id },
        select: { imageUrl: true },
      });
      if (!current) throw new NotFoundException('Service not found');
    }
    const imageUrl = dto.image_url?.trim() || null;
    await this.media.assertOwnUploads(
      user.id,
      [imageUrl],
      current?.imageUrl ? [current.imageUrl] : [],
    );

    if (
      dto.compare_at_price !== undefined &&
      dto.compare_at_price !== null &&
      dto.compare_at_price <= dto.price
    ) {
      throw new BadRequestException(
        'The original price has to be above the offer price',
      );
    }

    const currency = dto.currency ?? salon.currency;
    const price = new Prisma.Decimal(dto.price);
    const compareAt =
      dto.compare_at_price === undefined
        ? null
        : new Prisma.Decimal(dto.compare_at_price);

    // Normalised so the directory can sort and filter a mixed-currency menu by
    // price. Same reason `SellerOffer.priceSyp` exists, and through the same
    // service, so a salon and a boutique are converted at one rate.
    const priceSyp = (await this.rates.toSyp(Money.of(price, currency)))
      .toPrisma();

    const data = {
      salonId: salon.id,
      name: dto.name.trim(),
      description: dto.description?.trim() || null,
      category: dto.category,
      price,
      currency,
      compareAtPrice: compareAt,
      priceSyp,
      durationMinutes: dto.duration_minutes,
      bufferMinutes: dto.buffer_minutes ?? 0,
      location: dto.location ?? SalonServiceLocation.IN_SALON,
      imageUrl,
      isPackage: dto.is_package ?? false,
      isActive: dto.is_active ?? true,
      sortOrder: dto.sort_order ?? 0,
    };

    // A service that travels needs a salon that travels, or a customer is
    // offered a home visit the salon never agreed to.
    if (
      (data.location === SalonServiceLocation.AT_HOME ||
        data.location === SalonServiceLocation.BOTH) &&
      !salon.homeService
    ) {
      throw new BadRequestException(
        'Enable home service on the salon before offering a service at home',
      );
    }

    const service = await this.prisma.$transaction(async (tx) => {
      const row = serviceId
        ? await tx.salonService.update({
            where: { id: serviceId },
            data,
          })
        : await tx.salonService.create({ data });

      if (dto.package_service_ids && (dto.is_package ?? row.isPackage)) {
        await tx.salonPackageItem.deleteMany({ where: { packageId: row.id } });
        const members = dto.package_service_ids.filter((id) => id !== row.id);
        if (members.length > 0) {
          // Only her own services, so a package cannot quietly cite another
          // salon's menu.
          const owned = await tx.salonService.findMany({
            where: { id: { in: members }, salonId: salon.id },
            select: { id: true },
          });
          await tx.salonPackageItem.createMany({
            data: owned.map((member, index) => ({
              packageId: row.id,
              serviceId: member.id,
              sortOrder: index,
            })),
          });
        }
      }

      await this.refreshServicesCount(tx, salon.id);
      return row;
    });
    await this.media.markAttached(user.id, [imageUrl]);

    return serializeSalonService(service);
  }

  /**
   * Take a service off the menu.
   *
   * Deactivation, never deletion: the foreign key from `appointments` is
   * `RESTRICT`, because a booking must keep pointing at the thing it was
   * booked for. A woman's Thursday does not disappear because the salon
   * reorganised its price list on Tuesday.
   */
  async deactivateService(user: AuthUser, serviceId: string) {
    const salon = await this.requireOwned(user);
    const service = await this.prisma.salonService.findFirst({
      where: { id: serviceId, salonId: salon.id },
      select: { id: true },
    });
    if (!service) throw new NotFoundException('Service not found');

    await this.prisma.$transaction(async (tx) => {
      await tx.salonService.update({
        where: { id: service.id },
        data: { isActive: false },
      });
      await this.refreshServicesCount(tx, salon.id);
    });
    return { id: service.id, is_active: false };
  }

  /** The whole week at once. A partial timetable update is how a salon ends up
   * open on a day it meant to close. */
  async setHours(user: AuthUser, dto: SetWorkingHoursDto) {
    const salon = await this.requireOwned(user);

    const seen = new Set<number>();
    for (const day of dto.days) {
      if (seen.has(day.weekday)) {
        throw new BadRequestException(`Weekday ${day.weekday} listed twice`);
      }
      seen.add(day.weekday);
      if (!day.is_closed && day.closes_at <= day.opens_at) {
        throw new BadRequestException(
          `Weekday ${day.weekday} closes before it opens`,
        );
      }
    }

    await this.prisma.$transaction(async (tx) => {
      for (const day of dto.days) {
        await tx.salonWorkingHours.upsert({
          where: {
            salonId_weekday: { salonId: salon.id, weekday: day.weekday },
          },
          create: {
            salonId: salon.id,
            weekday: day.weekday,
            isClosed: day.is_closed ?? false,
            opensAt: day.opens_at,
            closesAt: day.closes_at,
            breakStartsAt: day.break_starts_at ?? null,
            breakEndsAt: day.break_ends_at ?? null,
          },
          update: {
            isClosed: day.is_closed ?? false,
            opensAt: day.opens_at,
            closesAt: day.closes_at,
            breakStartsAt: day.break_starts_at ?? null,
            breakEndsAt: day.break_ends_at ?? null,
          },
        });
      }
    });

    return this.mine(user.id);
  }

  async addClosure(user: AuthUser, dto: CreateClosureDto) {
    const salon = await this.requireOwned(user);
    const date = new Date(`${dto.date}T00:00:00.000Z`);
    await this.prisma.salonClosure.upsert({
      where: { salonId_date: { salonId: salon.id, date } },
      create: { salonId: salon.id, date, reason: dto.reason?.trim() || null },
      update: { reason: dto.reason?.trim() || null },
    });
    return { date: dto.date, reason: dto.reason ?? null };
  }

  async removeClosure(user: AuthUser, date: string) {
    const salon = await this.requireOwned(user);
    await this.prisma.salonClosure.deleteMany({
      where: { salonId: salon.id, date: new Date(`${date}T00:00:00.000Z`) },
    });
    return { date, removed: true };
  }

  /** The salon's answer under a review. At most one, edited in place. */
  async replyToReview(user: AuthUser, reviewId: string, dto: ReplyToReviewDto) {
    const salon = await this.requireOwned(user);
    const review = await this.prisma.salonReview.findFirst({
      where: { id: reviewId, salonId: salon.id },
      select: { id: true },
    });
    if (!review) throw new NotFoundException('Review not found');

    const updated = await this.prisma.salonReview.update({
      where: { id: review.id },
      data: { salonReply: dto.body.trim(), salonRepliedAt: new Date() },
      include: { user: true },
    });
    return serializeSalonReview(updated);
  }

  /**
   * The salon workspace's first screen, in one request: what needs answering,
   * who is coming today, and how the month is going.
   *
   * Takings are the frozen prices of COMPLETED appointments, grouped by
   * currency — never summed across two — and labelled as what was booked,
   * because the money changed hands at the chair and not here.
   */
  async summary(user: AuthUser, offsetMinutes = 180) {
    const salon = await this.requireOwned(user);
    const now = new Date();
    const local = new Date(now.getTime() + offsetMinutes * 60_000);
    const dayStart = new Date(
      Date.UTC(local.getUTCFullYear(), local.getUTCMonth(), local.getUTCDate()) -
        offsetMinutes * 60_000,
    );
    const dayEnd = new Date(dayStart.getTime() + 86_400_000);
    const weekEnd = new Date(dayStart.getTime() + 7 * 86_400_000);
    const monthStart = new Date(
      Date.UTC(local.getUTCFullYear(), local.getUTCMonth(), 1) -
        offsetMinutes * 60_000,
    );
    const live = { in: ['PENDING', 'CONFIRMED'] as const };

    const [
      pending,
      today,
      week,
      completedMonth,
      noShowMonth,
      takings,
      unanswered,
      nextUp,
    ] = await Promise.all([
      this.prisma.appointment.count({
        where: { salonId: salon.id, status: 'PENDING', startsAt: { gte: now } },
      }),
      this.prisma.appointment.count({
        where: {
          salonId: salon.id,
          status: { in: [...live.in] },
          startsAt: { gte: dayStart, lt: dayEnd },
        },
      }),
      this.prisma.appointment.count({
        where: {
          salonId: salon.id,
          status: { in: [...live.in] },
          startsAt: { gte: now, lt: weekEnd },
        },
      }),
      this.prisma.appointment.count({
        where: {
          salonId: salon.id,
          status: 'COMPLETED',
          startsAt: { gte: monthStart },
        },
      }),
      this.prisma.appointment.count({
        where: {
          salonId: salon.id,
          status: 'NO_SHOW',
          startsAt: { gte: monthStart },
        },
      }),
      this.prisma.appointment.groupBy({
        by: ['currency'],
        where: {
          salonId: salon.id,
          status: 'COMPLETED',
          startsAt: { gte: monthStart },
        },
        _sum: { price: true },
      }),
      this.prisma.salonReview.count({
        where: { salonId: salon.id, salonReply: null, status: 'APPROVED' },
      }),
      this.prisma.appointment.findMany({
        where: {
          salonId: salon.id,
          status: { in: [...live.in] },
          startsAt: { gte: now },
        },
        orderBy: { startsAt: 'asc' },
        take: 5,
        include: { customer: true, address: true },
      }),
    ]);

    const closedMonth = completedMonth + noShowMonth;
    return {
      salon_id: salon.id,
      status: salon.status,
      rating: salon.rating,
      reviews_count: salon.reviewsCount,
      services_count: salon.servicesCount,
      pending_requests: pending,
      today_count: today,
      week_count: week,
      completed_this_month: completedMonth,
      no_shows_this_month: noShowMonth,
      /// Of the visits that came due this month, the share that did not come.
      no_show_rate:
        closedMonth === 0 ? 0 : Number((noShowMonth / closedMonth).toFixed(3)),
      booked_value_this_month: takings.map((row) =>
        Money.of(row._sum.price ?? 0, row.currency).toJSON(),
      ),
      unanswered_reviews: unanswered,
      next_up: nextUp.map((appointment) => ({
        id: appointment.id,
        reference: appointment.reference,
        status: appointment.status,
        service_name: appointment.serviceName,
        starts_at: appointment.startsAt.toISOString(),
        at_home: appointment.atHome,
        customer_name: appointment.customer?.name ?? null,
      })),
      /// What stands between a draft and the directory, so the workspace can
      /// say "two steps left" instead of a disabled switch with no reason.
      checklist: {
        has_services: salon.servicesCount > 0,
        has_photo: Boolean(salon.logoUrl || salon.coverUrl),
        is_live: salon.status === SalonStatus.ACTIVE,
      },
    };
  }

  /** Reviews of her own salon, newest first, with or without her answer. */
  async ownReviews(user: AuthUser, page: number, limit: number, unanswered = false) {
    const salon = await this.requireOwned(user);
    const where: Prisma.SalonReviewWhereInput = {
      salonId: salon.id,
      ...(unanswered ? { salonReply: null } : {}),
    };
    const [rows, total] = await Promise.all([
      this.prisma.salonReview.findMany({
        where,
        orderBy: { createdAt: 'desc' },
        skip: (page - 1) * limit,
        take: limit,
        include: { user: true },
      }),
      this.prisma.salonReview.count({ where }),
    ]);
    return {
      data: rows.map(serializeSalonReview),
      pagination: buildMeta(page, limit, total, rows.length),
    };
  }

  /**
   * The salon's photographs, replaced as a whole.
   *
   * A gallery is edited as one ordered list — add, remove, reorder — and
   * sending the whole list is the only shape in which "she moved the third
   * photograph first" cannot be lost between two partial requests.
   */
  async setMedia(user: AuthUser, dto: SetSalonMediaDto) {
    const salon = await this.requireOwned(user);
    const current = await this.prisma.salonMedia.findMany({
      where: { salonId: salon.id },
      select: { url: true },
    });
    const urls = dto.items.map((item) => item.url.trim());
    if (new Set(urls).size !== urls.length) {
      throw new BadRequestException('The same photograph is listed twice');
    }
    await this.media.assertOwnUploads(
      user.id,
      urls,
      current.map((row) => row.url),
    );
    const hashes = await this.media.blurHashesFor(urls, user.id);

    await this.prisma.$transaction(async (tx) => {
      await tx.salonMedia.deleteMany({ where: { salonId: salon.id } });
      if (dto.items.length > 0) {
        await tx.salonMedia.createMany({
          data: dto.items.map((item, index) => ({
            salonId: salon.id,
            url: item.url.trim(),
            type: item.type ?? 'image',
            blurHash: hashes.get(item.url.trim()) ?? null,
            sortOrder: index,
          })),
        });
      }
    });
    await this.media.markAttached(user.id, urls);
    return this.mine(user.id);
  }

  /** Staff: the operator's word on a salon, with the reason on record. */
  async setStatusAsStaff(salonId: string, dto: AdminSalonStatusDto) {
    const salon = await this.prisma.salon.findUnique({
      where: { id: salonId },
      select: { id: true, status: true },
    });
    if (!salon) throw new NotFoundException('Salon not found');
    if (salon.status === dto.status) {
      throw new ConflictException(`The salon is already ${dto.status}`);
    }
    const updated = await this.prisma.salon.update({
      where: { id: salon.id },
      data: { status: dto.status },
    });
    return serializeSalonCard(updated);
  }

  /** Staff: the whole directory, any status, newest first. */
  async listAsStaff(query: SalonQueryDto & { status?: SalonStatus }) {
    const where: Prisma.SalonWhereInput = query.status
      ? { status: query.status }
      : {};
    if (query.q?.trim()) {
      where.name = { contains: query.q.trim(), mode: 'insensitive' };
    }
    const [rows, total] = await Promise.all([
      this.prisma.salon.findMany({
        where,
        orderBy: { createdAt: 'desc' },
        skip: query.skip,
        take: query.limit,
      }),
      this.prisma.salon.count({ where }),
    ]);
    return {
      data: rows.map((row) => serializeSalonCard(row)),
      pagination: buildMeta(query.page, query.limit, total, rows.length),
    };
  }

  // ── Helpers ──────────────────────────────────────────────────────────────

  /**
   * Whether this account may put a business in front of shoppers. A seller
   * whose application has been approved, or staff.
   */
  private async assertMayPublish(user: AuthUser) {
    if (user.role !== UserRole.SELLER) return;
    const owner = await this.prisma.user.findUnique({
      where: { id: user.id },
      select: { sellerVerifiedAt: true },
    });
    if (!owner?.sellerVerifiedAt) {
      throw new ForbiddenException({
        code: 'BUSINESS_NOT_VERIFIED',
        message: 'بتقدري تنشري صالونكِ بعد ما نوافق على طلبكِ',
      });
    }
  }

  /**
   * The salon this account owns, or a refusal.
   *
   * Every owner-side write goes through here, so ownership is checked once
   * rather than in each of the nine handlers that need it.
   */
  async requireOwned(user: AuthUser) {
    const salon = await this.prisma.salon.findFirst({
      where: { ownerId: user.id },
    });
    if (!salon) {
      throw new NotFoundException('You do not have a salon yet');
    }
    return salon;
  }

  private assertMayOwn(user: AuthUser) {
    // A seller, or staff acting on her behalf. Deliberately not "anybody with
    // an account": a salon in the directory is a business the platform is
    // answerable for, and seller verification is the process that vets one.
    const allowed: UserRole[] = [
      UserRole.SELLER,
      UserRole.ADMIN,
      UserRole.SUPER_ADMIN,
      UserRole.OPERATIONS_ADMIN,
    ];
    if (!allowed.includes(user.role)) {
      throw new ForbiddenException(
        'Apply to sell on Ohara before opening a salon',
      );
    }
  }

  private async refreshServicesCount(
    tx: Prisma.TransactionClient,
    salonId: string,
  ) {
    const stats = await tx.salonService.aggregate({
      where: { salonId, isActive: true },
      _count: { _all: true },
      _min: { priceSyp: true },
    });
    await tx.salon.update({
      where: { id: salonId },
      data: {
        servicesCount: stats._count._all,
        minPriceSyp: stats._min.priceSyp,
      },
    });
  }

  private orderFor(sort?: string): Prisma.SalonOrderByWithRelationInput[] {
    switch (sort) {
      case 'reviews':
        return [{ reviewsCount: 'desc' }, { rating: 'desc' }];
      case 'newest':
        return [{ createdAt: 'desc' }];
      // A salon with no priced menu sorts last either way: «الأرخص» is a
      // question about salons that have answered it.
      case 'price_asc':
        return [{ minPriceSyp: { sort: 'asc', nulls: 'last' } }, { rating: 'desc' }];
      case 'price_desc':
        return [{ minPriceSyp: { sort: 'desc', nulls: 'last' } }, { rating: 'desc' }];
      default:
        // Featured first, then the best reviewed. A salon with no reviews yet
        // sorts under one with them, which is the honest order for a directory
        // whose whole purpose is trust.
        return [
          { isFeatured: 'desc' },
          { rating: 'desc' },
          { reviewsCount: 'desc' },
        ];
    }
  }

  private async directoryWhere(
    query: SalonQueryDto,
  ): Promise<Prisma.SalonWhereInput> {
    const and: Prisma.SalonWhereInput[] = [{ status: SalonStatus.ACTIVE }];

    if (query.governorate) and.push({ governorate: query.governorate });
    if (query.city) and.push({ city: query.city });
    if (query.home_service) and.push({ homeService: true });
    if (query.min_rating !== undefined) {
      and.push({ rating: { gte: query.min_rating } });
    }

    // Every service filter is a relation filter on the *same* service, not on
    // the salon: "a nail service under 50,000" must be one service that is
    // both, and splitting them across two `some` clauses would match a salon
    // with expensive nails and a cheap haircut.
    const service: Prisma.SalonServiceWhereInput = { isActive: true };
    let hasServiceFilter = false;
    if (query.category) {
      service.category = query.category;
      hasServiceFilter = true;
    }
    if (query.min_price !== undefined || query.max_price !== undefined) {
      service.priceSyp = {
        ...(query.min_price !== undefined ? { gte: query.min_price } : {}),
        ...(query.max_price !== undefined ? { lte: query.max_price } : {}),
      };
      hasServiceFilter = true;
    }
    if (hasServiceFilter) and.push({ services: { some: service } });

    if (query.q?.trim()) {
      const term = query.q.trim();
      // Folded and transliterated, so «صالون» and «صالون» with a different
      // hamza match — the same key `reem_search_key` builds for the catalogue.
      // Matched in JavaScript against the same helper rather than in SQL,
      // because the directory is small and a raw query here would need the
      // function to exist on every database this runs against.
      const folded = searchKey(term);
      and.push({
        OR: [
          { name: { contains: term, mode: 'insensitive' } },
          { tagline: { contains: term, mode: 'insensitive' } },
          { city: { contains: term, mode: 'insensitive' } },
          { governorate: { contains: term, mode: 'insensitive' } },
          { services: { some: { name: { contains: term, mode: 'insensitive' } } } },
          ...(folded && folded !== term.toLowerCase()
            ? [{ name: { contains: folded, mode: 'insensitive' as const } }]
            : []),
        ],
      });
    }

    return { AND: and };
  }

  private isUuid(value: string): boolean {
    return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(
      value,
    );
  }

  /**
   * A readable, stable, unique slug.
   *
   * Arabic names transliterate through the same helper the catalogue search
   * uses, so «صالون لمى» becomes `salwn-lma` rather than a row of percent
   * escapes in a shared link.
   */
  private async uniqueSlug(
    tx: Prisma.TransactionClient,
    name: string,
  ): Promise<string> {
    const base =
      searchKey(name)
        .replace(/[^a-z0-9]+/g, '-')
        .replace(/^-+|-+$/g, '')
        .slice(0, 40) || 'salon';

    for (let attempt = 0; attempt < 50; attempt += 1) {
      const candidate = attempt === 0 ? base : `${base}-${attempt + 1}`;
      const clash = await tx.salon.findUnique({
        where: { slug: candidate },
        select: { id: true },
      });
      if (!clash) return candidate;
    }
    // Fifty salons called the same thing is not a case worth a nicer answer.
    return `${base}-${Date.now().toString(36)}`;
  }
}

/** The filter vocabulary, in the order the sheet draws it. */
export const SALON_CATEGORIES = [
  'HAIR',
  'NAILS',
  'SKIN',
  'MAKEUP',
  'LASHES_BROWS',
  'HAIR_REMOVAL',
  'MASSAGE_SPA',
  'BRIDAL',
  'OTHER',
] as const;
