import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  Logger,
  NotFoundException,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { randomBytes } from 'node:crypto';
import {
  NotificationCategory,
  NotificationChannel,
  NotificationType,
  Prisma,
  RentalActor,
  RentalBookingStatus,
  RentalFulfilment,
  RentalShopStatus,
  ReviewStatus,
} from '@prisma/client';
import { PrismaService } from '../../prisma/prisma.service';
import { AuthUser } from '../../common/decorators/current-user.decorator';
import { buildMeta } from '../../common/dto/pagination.dto';
import { NotificationsService } from '../notifications/notifications.service';
import {
  CancelRentalDto,
  CompleteRentalDto,
  CreateRentalBookingDto,
  DeclineRentalDto,
  RentalBookingQueryDto,
  RentalQuoteQueryDto,
  RentalShopNoteDto,
  RescheduleRentalDto,
  ReviewRentalDto,
} from './dto/rentals.dto';
import { RangeRefusal, RentalAvailabilityService } from './rental-availability.service';
import { addDays, daysBetween, formatDate, lateDays, parseDate } from './rental-dates';
import {
  LIVE_RENTAL_STATUSES,
  serializeRentalBooking,
  serializeRentalReview,
} from './rentals.serializer';

const BOOKING_INCLUDE = {
  shop: true,
  address: true,
  review: true,
  item: { include: { media: { orderBy: { sortOrder: 'asc' as const }, take: 1 } } },
} satisfies Prisma.RentalBookingInclude;

/** The words a refusal is given in, keyed by its stable code. */
const REFUSALS: Record<RangeRefusal, string> = {
  invalid_dates: 'تاريخ الإرجاع لازم يكون بعد تاريخ الاستلام',
  too_soon: 'هالتاريخ قريب كتير — المحل بيحتاج وقت يجهّز القطعة',
  beyond_horizon: 'هالتاريخ أبعد من تقويم المحل',
  too_short: 'مدة الإيجار أقصر من الحد الأدنى للمحل',
  too_long: 'مدة الإيجار أطول من الحد الأعلى للمحل',
  beyond_base_period: 'هالقطعة ما بتتأجّر لأكتر من مدتها الأساسية',
  pickup_day_closed: 'المحل مسكّر بيوم الاستلام',
  return_day_closed: 'المحل مسكّر بيوم الإرجاع',
  unavailable: 'هالمقاس محجوز بهالأيام',
};

/**
 * Renting, and everything that happens to a rental afterwards.
 *
 * ## The invariant
 *
 * **A piece is never lent twice for the same day.** A size has `quantity`
 * units. A booking holds one from `startDate` through `blockedUntil` — the
 * return date plus the shop's cleaning days. Inside a transaction the size row
 * is locked `FOR UPDATE`, the most units busy on any day of the new range is
 * counted exactly, and the booking is admitted only if that peak is below the
 * quantity. The lock is on the *size*: two women renting different dresses
 * never wait on each other; two after the last size-38 of the same one do.
 *
 * ## No money
 *
 * Price, deposit, delivery fee, late fee and deposit deduction are recorded
 * here and settled at the counter. Nothing posts to the ledger, nothing is
 * escrowed, no commission is taken — for the reason appointments carry none:
 * the platform's financial kernel is written for parcels that ship, and a
 * rental has no shipment to release escrow on. A deposit through the platform,
 * if it is ever wanted, is a `Payment` against the booking and a release on
 * COMPLETED; nothing below would change.
 */
@Injectable()
export class RentalBookingsService {
  private readonly logger = new Logger(RentalBookingsService.name);

  constructor(
    private readonly prisma: PrismaService,
    private readonly availability: RentalAvailabilityService,
    private readonly notifications: NotificationsService,
    private readonly config: ConfigService,
  ) {}

  // ── Quoting and booking ──────────────────────────────────────────────────

  /** What a range would cost, and whether it can be had — without holding it. */
  async quote(itemId: string, query: RentalQuoteQueryDto) {
    const { item, variant } = await this.liveItem(itemId, query.variant_id);
    const range = await this.availability.checkRange(item.shop, item, query.start_date, query.end_date);
    const fulfilment = query.fulfilment ?? RentalFulfilment.PICKUP;
    const deliveryFee =
      fulfilment === RentalFulfilment.DELIVERY ? (item.shop.deliveryFee ?? new Prisma.Decimal(0)) : new Prisma.Decimal(0);
    const c = item.currency;
    if (!range.ok) {
      return { available: false, reason: range.reason, message: REFUSALS[range.reason] };
    }
    const busy = await this.availability.peakBusy(variant.id, range.start, range.blockedUntil);
    const available = busy < variant.quantity;
    return {
      available,
      reason: available ? null : 'unavailable',
      message: available ? null : REFUSALS.unavailable,
      start_date: formatDate(range.start),
      end_date: formatDate(range.end),
      rental_days: range.days,
      rental_price: { amount: range.total.toFixed(4), currency: c },
      delivery_fee: { amount: deliveryFee.toFixed(4), currency: c },
      total: { amount: range.total.add(deliveryFee).toFixed(4), currency: c },
      deposit: { amount: item.deposit.toFixed(4), currency: c },
      late_fee_per_day: item.lateFeePerDay
        ? { amount: item.lateFeePerDay.toFixed(4), currency: c }
        : null,
      /// The day the piece is free again for the next woman — shown to the
      /// shop, and to her as "please return by".
      blocked_until: formatDate(range.blockedUntil),
      instant: item.shop.instantBooking,
    };
  }

  async book(user: AuthUser, itemId: string, dto: CreateRentalBookingDto) {
    const { item, variant } = await this.liveItem(itemId, dto.variant_id);
    if (item.shop.ownerId === user.id) {
      throw new ForbiddenException('You cannot rent from your own shop');
    }

    const fulfilment = dto.fulfilment ?? RentalFulfilment.PICKUP;
    let addressId: string | null = null;
    if (fulfilment === RentalFulfilment.DELIVERY) {
      if (!item.shop.delivers) throw new BadRequestException('This shop does not deliver');
      if (!dto.address_id) throw new BadRequestException('A delivery needs an address');
      const address = await this.prisma.address.findFirst({
        where: { id: dto.address_id, userId: user.id },
        select: { id: true },
      });
      if (!address) throw new NotFoundException('Address not found');
      addressId = address.id;
    }

    const range = await this.availability.checkRange(item.shop, item, dto.start_date, dto.end_date);
    if (!range.ok) this.refuse(range.reason);

    const instant = item.shop.instantBooking;
    const deliveryFee =
      fulfilment === RentalFulfilment.DELIVERY
        ? (item.shop.deliveryFee ?? new Prisma.Decimal(0))
        : new Prisma.Decimal(0);

    const booking = await this.prisma.$transaction(async (tx) => {
      // ── The lock ──────────────────────────────────────────────────────
      await tx.$queryRaw`SELECT id FROM rental_item_variants WHERE id = ${variant.id}::uuid FOR UPDATE`;

      // Re-read under the lock: the shop may have just lowered the quantity.
      const fresh = await tx.rentalItemVariant.findUniqueOrThrow({ where: { id: variant.id } });
      const busy = await this.availability.peakBusy(variant.id, range.start, range.blockedUntil, tx);
      if (!fresh.isActive || busy >= fresh.quantity) {
        throw new ConflictException({ code: 'RENTAL_UNAVAILABLE', message: REFUSALS.unavailable });
      }

      // One live rental of the same piece per woman for overlapping days, so a
      // double tap on a slow connection does not hold two dresses.
      const hers = await tx.rentalBooking.count({
        where: {
          customerId: user.id,
          itemId: item.id,
          status: { in: LIVE_RENTAL_STATUSES },
          startDate: { lte: range.end },
          endDate: { gte: range.start },
        },
      });
      if (hers > 0) {
        throw new ConflictException('You already have this piece booked for those days');
      }

      return tx.rentalBooking.create({
        data: {
          reference: this.reference(),
          shopId: item.shopId,
          customerId: user.id,
          itemId: item.id,
          variantId: variant.id,
          status: instant ? RentalBookingStatus.CONFIRMED : RentalBookingStatus.REQUESTED,
          confirmedAt: instant ? new Date() : null,
          startDate: range.start,
          endDate: range.end,
          blockedUntil: range.blockedUntil,
          itemTitle: item.title,
          size: variant.size,
          rentalDays: range.days,
          rentalPrice: range.total,
          deposit: item.deposit,
          deliveryFee,
          lateFeePerDay: item.lateFeePerDay,
          currency: item.currency,
          fulfilment,
          addressId,
          customerNote: dto.note?.trim() || null,
        },
        include: BOOKING_INCLUDE,
      });
    });

    await this.prisma.$transaction([
      this.prisma.rentalShop.update({
        where: { id: item.shopId },
        data: { bookingsCount: { increment: 1 } },
      }),
      this.prisma.rentalItem.update({
        where: { id: item.id },
        data: { bookingsCount: { increment: 1 } },
      }),
    ]);

    await this.notify(item.shop.ownerId, {
      title: instant ? 'حجز إيجار جديد' : 'طلب إيجار جديد',
      body: `${booking.itemTitle} (${booking.size}) — ${this.range(booking.startDate, booking.endDate)}`,
      bookingId: booking.id,
    });
    return serializeRentalBooking(booking, this.availability.today());
  }

  // ── Her side ─────────────────────────────────────────────────────────────

  async mine(userId: string, query: RentalBookingQueryDto) {
    const where: Prisma.RentalBookingWhereInput = {
      customerId: userId,
      ...this.filterWhere(query.filter),
    };
    const [rows, total] = await Promise.all([
      this.prisma.rentalBooking.findMany({
        where,
        orderBy: query.filter === 'past' ? { startDate: 'desc' } : { startDate: 'asc' },
        skip: query.skip,
        take: query.limit,
        include: BOOKING_INCLUDE,
      }),
      this.prisma.rentalBooking.count({ where }),
    ]);
    const today = this.availability.today();
    return {
      data: rows.map((row) => serializeRentalBooking(row, today)),
      pagination: buildMeta(query.page, query.limit, total, rows.length),
    };
  }

  async detail(user: AuthUser, id: string) {
    const booking = await this.prisma.rentalBooking.findUnique({
      where: { id },
      include: { ...BOOKING_INCLUDE, customer: true },
    });
    if (!booking) throw new NotFoundException('Rental not found');
    const isCustomer = booking.customerId === user.id;
    const isShop = booking.shop.ownerId === user.id;
    if (!isCustomer && !isShop) throw new ForbiddenException('That is not your rental');
    return serializeRentalBooking(
      isShop ? booking : { ...booking, customer: null },
      this.availability.today(),
    );
  }

  /**
   * Either side calls it off before pickup. Late is recorded, not refused —
   * a bride whose wedding moved cannot be made to collect a dress.
   */
  async cancel(user: AuthUser, id: string, dto: CancelRentalDto) {
    const booking = await this.load(id);
    const isCustomer = booking.customerId === user.id;
    const isShop = booking.shop.ownerId === user.id;
    if (!isCustomer && !isShop) throw new ForbiddenException('That is not your rental');
    const from: RentalBookingStatus[] = [RentalBookingStatus.REQUESTED, RentalBookingStatus.CONFIRMED];
    if (!from.includes(booking.status)) {
      throw new ConflictException('This rental can no longer be cancelled');
    }

    const pickupAt = this.pickupInstant(booking.startDate, booking.shop.opensAt);
    const late =
      isCustomer &&
      booking.status === RentalBookingStatus.CONFIRMED &&
      pickupAt.getTime() - Date.now() < booking.shop.cancellationHours * 3_600_000;

    const updated = await this.move(id, from, {
      status: RentalBookingStatus.CANCELLED,
      cancelledAt: new Date(),
      cancelledBy: isCustomer ? RentalActor.CUSTOMER : RentalActor.SHOP,
      cancellationReason: dto.reason?.trim() || null,
      cancelledLate: late,
    });
    await this.notify(isCustomer ? booking.shop.ownerId : booking.customerId, {
      title: isCustomer ? 'أُلغي حجز إيجار' : 'أُلغي حجز الإيجار',
      body: `${updated.itemTitle} — ${this.range(updated.startDate, updated.endDate)}`,
      bookingId: id,
    });
    return this.serialize(updated);
  }

  /**
   * Move the dates, under the same lock a booking takes, so the old days are
   * released and the new ones claimed in one step. Her move needs the shop's
   * yes again unless the shop books instantly; the shop's move is confirmed by
   * the act.
   */
  async reschedule(user: AuthUser, id: string, dto: RescheduleRentalDto) {
    const booking = await this.load(id);
    const isCustomer = booking.customerId === user.id;
    const isShop = booking.shop.ownerId === user.id;
    if (!isCustomer && !isShop) throw new ForbiddenException('That is not your rental');
    const from: RentalBookingStatus[] = [RentalBookingStatus.REQUESTED, RentalBookingStatus.CONFIRMED];
    if (!from.includes(booking.status)) {
      throw new ConflictException('Only a rental not yet collected can be moved');
    }
    if (booking.startDate.getTime() <= this.availability.today().getTime()) {
      throw new ConflictException('A rental cannot be moved on or after its pickup day');
    }
    const max = this.config.get<number>('rentals.maxReschedules') ?? 2;
    if (isCustomer && booking.rescheduleCount >= max) {
      throw new ConflictException({
        code: 'RESCHEDULE_LIMIT',
        message: 'غيّرتِ مواعيد هالحجز أكتر من مرة — تواصلي مع المحل',
      });
    }

    const item = await this.prisma.rentalItem.findUniqueOrThrow({ where: { id: booking.itemId } });
    const range = await this.availability.checkRange(booking.shop, item, dto.start_date, dto.end_date);
    if (!range.ok) this.refuse(range.reason);
    if (
      range.start.getTime() === booking.startDate.getTime() &&
      range.end.getTime() === booking.endDate.getTime()
    ) {
      throw new BadRequestException('Those are the dates it is already booked for');
    }

    const instantlyConfirmed = isShop || booking.shop.instantBooking;
    const updated = await this.prisma.$transaction(async (tx) => {
      await tx.$queryRaw`SELECT id FROM rental_item_variants WHERE id = ${booking.variantId}::uuid FOR UPDATE`;
      const variant = await tx.rentalItemVariant.findUniqueOrThrow({ where: { id: booking.variantId } });
      const busy = await this.availability.peakBusy(
        booking.variantId,
        range.start,
        range.blockedUntil,
        tx,
        booking.id,
      );
      if (busy >= variant.quantity) {
        throw new ConflictException({ code: 'RENTAL_UNAVAILABLE', message: REFUSALS.unavailable });
      }
      const moved = await tx.rentalBooking.updateMany({
        where: { id: booking.id, status: booking.status },
        data: {
          startDate: range.start,
          endDate: range.end,
          blockedUntil: range.blockedUntil,
          rentalDays: range.days,
          // Repriced for the new length at the piece's current rates — a
          // longer rental costs more days. The deposit she was quoted stands.
          rentalPrice: range.total,
          status: instantlyConfirmed ? RentalBookingStatus.CONFIRMED : RentalBookingStatus.REQUESTED,
          confirmedAt: instantlyConfirmed ? new Date() : null,
          rescheduledAt: new Date(),
          rescheduledBy: isCustomer ? RentalActor.CUSTOMER : RentalActor.SHOP,
          rescheduleCount: { increment: 1 },
          pickupReminderSentAt: null,
          returnReminderSentAt: null,
          ...(dto.reason?.trim()
            ? isCustomer
              ? { customerNote: dto.reason.trim() }
              : { shopNote: dto.reason.trim() }
            : {}),
        },
      });
      if (moved.count === 0) throw new ConflictException('This rental changed — reload it');
      return tx.rentalBooking.findUniqueOrThrow({
        where: { id: booking.id },
        include: { ...BOOKING_INCLUDE, customer: true },
      });
    });

    await this.notify(isCustomer ? booking.shop.ownerId : booking.customerId, {
      title: isCustomer ? 'طلب تغيير مواعيد إيجار' : 'تغيّرت مواعيد إيجارك',
      body: `${updated.itemTitle} — ${this.range(updated.startDate, updated.endDate)}`,
      bookingId: id,
    });
    return this.serialize(updated, isShop);
  }

  async review(user: AuthUser, id: string, dto: ReviewRentalDto) {
    const booking = await this.prisma.rentalBooking.findUnique({
      where: { id },
      include: { review: true, shop: { select: { ownerId: true } } },
    });
    if (!booking) throw new NotFoundException('Rental not found');
    if (booking.customerId !== user.id) throw new ForbiddenException('That is not your rental');
    if (booking.status !== RentalBookingStatus.COMPLETED) {
      throw new ConflictException('You can review a rental once it has been returned and closed');
    }
    if (booking.review) throw new ConflictException('You have already reviewed this rental');

    const review = await this.prisma.$transaction(async (tx) => {
      const created = await tx.rentalReview.create({
        data: {
          bookingId: booking.id,
          shopId: booking.shopId,
          itemId: booking.itemId,
          userId: user.id,
          rating: dto.rating,
          fit: dto.fit ?? null,
          body: dto.body?.trim() || null,
        },
        include: { user: true },
      });
      await this.refreshRatings(tx, booking.shopId, booking.itemId);
      return created;
    });
    await this.notify(booking.shop.ownerId, {
      title: 'تقييم جديد',
      body: `${dto.rating} ★ — ${booking.itemTitle}`,
      bookingId: booking.id,
    });
    return serializeRentalReview(review);
  }

  // ── The shop's side ──────────────────────────────────────────────────────

  async queue(user: AuthUser, query: RentalBookingQueryDto) {
    const shop = await this.prisma.rentalShop.findFirst({ where: { ownerId: user.id } });
    if (!shop) throw new NotFoundException('You do not have a rental shop yet');
    const today = this.availability.today();
    let dateWhere: Prisma.RentalBookingWhereInput = {};
    if (query.date) {
      const date = parseDate(query.date);
      if (!date) throw new BadRequestException('Not a date');
      dateWhere = { OR: [{ startDate: date }, { endDate: date }] };
    }
    const where: Prisma.RentalBookingWhereInput = {
      shopId: shop.id,
      ...this.filterWhere(query.filter, today),
      ...dateWhere,
    };
    const [rows, total] = await Promise.all([
      this.prisma.rentalBooking.findMany({
        where,
        orderBy: query.filter === 'past' ? { startDate: 'desc' } : [{ startDate: 'asc' }, { createdAt: 'asc' }],
        skip: query.skip,
        take: query.limit,
        include: { ...BOOKING_INCLUDE, customer: true },
      }),
      this.prisma.rentalBooking.count({ where }),
    ]);
    return {
      data: rows.map((row) => serializeRentalBooking(row, today)),
      pagination: buildMeta(query.page, query.limit, total, rows.length),
    };
  }

  async confirm(user: AuthUser, id: string, dto: RentalShopNoteDto) {
    const booking = await this.ownedByShop(user, id);
    const updated = await this.move(id, [RentalBookingStatus.REQUESTED], {
      status: RentalBookingStatus.CONFIRMED,
      confirmedAt: new Date(),
      ...this.note(dto.note),
    });
    await this.notify(booking.customerId, {
      title: 'تم تأكيد حجز الإيجار',
      body: `${updated.itemTitle} (${updated.size}) — الاستلام ${this.day(updated.startDate)}`,
      bookingId: id,
    });
    return this.serialize(updated, true);
  }

  async decline(user: AuthUser, id: string, dto: DeclineRentalDto) {
    const booking = await this.ownedByShop(user, id);
    const updated = await this.move(id, [RentalBookingStatus.REQUESTED], {
      status: RentalBookingStatus.DECLINED,
      cancelledAt: new Date(),
      cancelledBy: RentalActor.SHOP,
      cancellationReason: dto.reason.trim(),
    });
    await this.notify(booking.customerId, {
      title: 'ما قدر المحل يأكّد طلبك',
      body: `${updated.itemTitle} — ${dto.reason.trim()}`,
      bookingId: id,
    });
    return this.serialize(updated, true);
  }

  /** She collected it. Not before the pickup day: the unit may still be at the cleaner's. */
  async pickedUp(user: AuthUser, id: string, dto: RentalShopNoteDto) {
    const booking = await this.ownedByShop(user, id);
    if (booking.startDate.getTime() > this.availability.today().getTime()) {
      throw new ConflictException({
        code: 'RENTAL_NOT_STARTED',
        message: 'لسا ما إجا يوم الاستلام',
      });
    }
    const updated = await this.move(id, [RentalBookingStatus.CONFIRMED], {
      status: RentalBookingStatus.PICKED_UP,
      pickedUpAt: new Date(),
      ...this.note(dto.note),
    });
    await this.notify(booking.customerId, {
      title: 'استلمتِ القطعة — بتمنّالك مناسبة حلوة',
      body: `موعد الإرجاع ${this.day(updated.endDate)}`,
      bookingId: id,
    });
    return this.serialize(updated, true);
  }

  /**
   * It came back. Late days are counted from the return date to today, and
   * the fee they cost is recorded — the shop can still waive it at close.
   */
  async returned(user: AuthUser, id: string, dto: RentalShopNoteDto) {
    const booking = await this.ownedByShop(user, id);
    const late = lateDays(booking.endDate, this.availability.today());
    const fee = (booking.lateFeePerDay ?? new Prisma.Decimal(0)).mul(late);
    const updated = await this.move(id, [RentalBookingStatus.PICKED_UP], {
      status: RentalBookingStatus.RETURNED,
      returnedAt: new Date(),
      lateDays: late,
      lateFee: fee,
      ...this.note(dto.note),
    });
    return this.serialize(updated, true);
  }

  /** Checked and settled: the deposit goes back less any deduction. */
  async complete(user: AuthUser, id: string, dto: CompleteRentalDto) {
    const booking = await this.ownedByShop(user, id);
    const deduction = new Prisma.Decimal(dto.deposit_deduction ?? 0);
    if (deduction.greaterThan(booking.deposit)) {
      throw new BadRequestException('A deduction cannot be more than the deposit');
    }
    if (deduction.greaterThan(0) && !dto.deduction_reason?.trim()) {
      // A deduction with no reason is the start of an argument. The reason is
      // shown to her on the booking.
      throw new BadRequestException('Say why part of the deposit is kept');
    }
    const updated = await this.move(id, [RentalBookingStatus.RETURNED], {
      status: RentalBookingStatus.COMPLETED,
      completedAt: new Date(),
      depositDeduction: deduction,
      deductionReason: deduction.greaterThan(0) ? dto.deduction_reason!.trim() : null,
      ...(dto.waive_late_fee ? { lateFee: new Prisma.Decimal(0) } : {}),
      ...this.note(dto.note),
    });
    const refund = updated.deposit.sub(updated.depositDeduction);
    await this.notify(booking.customerId, {
      title: 'انسكّر حجز الإيجار',
      body: deduction.greaterThan(0)
        ? `رجع لك ${refund.toFixed(0)} من التأمين — ${updated.deductionReason}. شو رأيك بالقطعة؟`
        : 'رجع لك التأمين كامل. شو رأيك بالقطعة؟',
      bookingId: id,
    });
    return this.serialize(updated, true);
  }

  async noShow(user: AuthUser, id: string, dto: RentalShopNoteDto) {
    const booking = await this.ownedByShop(user, id);
    if (booking.startDate.getTime() > this.availability.today().getTime()) {
      throw new ConflictException({
        code: 'RENTAL_NOT_STARTED',
        message: 'ما فيكِ تسجّلي غياب قبل يوم الاستلام',
      });
    }
    const updated = await this.move(id, [RentalBookingStatus.CONFIRMED], {
      status: RentalBookingStatus.NO_SHOW,
      ...this.note(dto.note),
    });
    await this.notify(booking.customerId, {
      title: 'سُجّل حجزك كغياب',
      body: `${updated.itemTitle}. إذا في سوء فهم، تواصلي مع المحل.`,
      bookingId: id,
    });
    return this.serialize(updated, true);
  }

  // ── The sweeps ───────────────────────────────────────────────────────────

  /**
   * Requests nobody answered. Withdrawn after `requestExpiryHours`, or once
   * the pickup day has come — a dress held for an unanswered request is a
   * dress nobody else can book for the wedding season.
   */
  async expireRequests(now: Date = new Date()): Promise<number> {
    const hours = this.config.get<number>('rentals.requestExpiryHours') ?? 48;
    const today = this.availability.today(now);
    const stale = await this.prisma.rentalBooking.findMany({
      where: {
        status: RentalBookingStatus.REQUESTED,
        OR: [
          { createdAt: { lt: new Date(now.getTime() - hours * 3_600_000) } },
          { startDate: { lte: today } },
        ],
      },
      select: { id: true, customerId: true, itemTitle: true },
      take: 200,
    });
    let expired = 0;
    for (const booking of stale) {
      const moved = await this.prisma.rentalBooking.updateMany({
        where: { id: booking.id, status: RentalBookingStatus.REQUESTED },
        data: {
          status: RentalBookingStatus.CANCELLED,
          cancelledAt: now,
          cancelledBy: RentalActor.SYSTEM,
          cancellationReason: 'لم يردّ المحل على الطلب بالوقت',
        },
      });
      if (moved.count === 0) continue;
      expired += 1;
      await this.notify(booking.customerId, {
        title: 'انتهت مهلة طلب الإيجار',
        body: `المحل ما ردّ على طلب ${booking.itemTitle}. فيكِ تختاري قطعة تانية.`,
        bookingId: booking.id,
      });
    }
    return expired;
  }

  /** «استلام بكرا» and «الإرجاع بكرا», once each, claimed before sending. */
  async sendReminders(now: Date = new Date()): Promise<{ pickups: number; returns: number }> {
    const today = this.availability.today(now);
    const pickupLead = Math.ceil((this.config.get<number>('rentals.pickupReminderLeadHours') ?? 24) / 24);
    const returnLead = Math.ceil((this.config.get<number>('rentals.returnReminderLeadHours') ?? 24) / 24);

    let pickups = 0;
    const duePickups = await this.prisma.rentalBooking.findMany({
      where: {
        status: RentalBookingStatus.CONFIRMED,
        pickupReminderSentAt: null,
        startDate: { gte: today, lte: addDays(today, pickupLead) },
      },
      include: { shop: { select: { name: true } } },
      take: 200,
    });
    for (const booking of duePickups) {
      const claimed = await this.prisma.rentalBooking.updateMany({
        where: { id: booking.id, pickupReminderSentAt: null },
        data: { pickupReminderSentAt: now },
      });
      if (claimed.count === 0) continue;
      pickups += 1;
      await this.notify(booking.customerId, {
        title: 'تذكير باستلام القطعة',
        body: `${booking.itemTitle} من ${booking.shop.name} — ${this.day(booking.startDate)}`,
        bookingId: booking.id,
      });
    }

    let returns = 0;
    const dueReturns = await this.prisma.rentalBooking.findMany({
      where: {
        status: RentalBookingStatus.PICKED_UP,
        returnReminderSentAt: null,
        endDate: { gte: today, lte: addDays(today, returnLead) },
      },
      include: { shop: { select: { name: true } } },
      take: 200,
    });
    for (const booking of dueReturns) {
      const claimed = await this.prisma.rentalBooking.updateMany({
        where: { id: booking.id, returnReminderSentAt: null },
        data: { returnReminderSentAt: now },
      });
      if (claimed.count === 0) continue;
      returns += 1;
      await this.notify(booking.customerId, {
        title: 'تذكير بإرجاع القطعة',
        body: `${booking.itemTitle} لـ ${booking.shop.name} — ${this.day(booking.endDate)}`,
        bookingId: booking.id,
      });
    }
    return { pickups, returns };
  }

  /**
   * Late returns: one message a day to her, and to the shop, while it is out.
   * `overdueNotifiedOn` is the day last told, so catch-up passes are a no-op.
   */
  async notifyOverdue(now: Date = new Date()): Promise<number> {
    const today = this.availability.today(now);
    const late = await this.prisma.rentalBooking.findMany({
      where: {
        status: RentalBookingStatus.PICKED_UP,
        endDate: { lt: today },
        OR: [{ overdueNotifiedOn: null }, { overdueNotifiedOn: { lt: today } }],
      },
      include: { shop: { select: { ownerId: true, name: true } } },
      take: 200,
    });
    let told = 0;
    for (const booking of late) {
      const claimed = await this.prisma.rentalBooking.updateMany({
        where: {
          id: booking.id,
          OR: [{ overdueNotifiedOn: null }, { overdueNotifiedOn: { lt: today } }],
        },
        data: { overdueNotifiedOn: today },
      });
      if (claimed.count === 0) continue;
      told += 1;
      const days = daysBetween(booking.endDate, today);
      const fee = booking.lateFeePerDay
        ? ` — ${booking.lateFeePerDay.mul(days).toFixed(0)} رسوم تأخير لهلأ`
        : '';
      await this.notify(booking.customerId, {
        title: 'تأخّر إرجاع القطعة',
        body: `${booking.itemTitle} متأخرة ${days} يوم${fee}. رجّعيها لـ ${booking.shop.name} بأقرب وقت.`,
        bookingId: booking.id,
      });
      await this.notify(booking.shop.ownerId, {
        title: 'قطعة متأخرة',
        body: `${booking.itemTitle} (${booking.reference}) متأخرة ${days} يوم`,
        bookingId: booking.id,
      });
    }
    return told;
  }

  /**
   * A confirmed rental whose whole range has passed without a pickup is a
   * no-show the shop forgot to record. Marked by the platform so the piece's
   * calendar and her list stop calling it upcoming.
   */
  async closeUncollected(now: Date = new Date()): Promise<number> {
    const today = this.availability.today(now);
    const result = await this.prisma.rentalBooking.updateMany({
      where: { status: RentalBookingStatus.CONFIRMED, endDate: { lt: today } },
      data: { status: RentalBookingStatus.NO_SHOW, shopNote: 'سُجّل تلقائياً: لم تُستلم القطعة' },
    });
    return result.count;
  }

  // ── Helpers ──────────────────────────────────────────────────────────────

  private async liveItem(itemId: string, variantId: string) {
    const item = await this.prisma.rentalItem.findUnique({
      where: { id: itemId },
      include: { shop: true },
    });
    if (!item || !item.isActive || item.shop.status !== RentalShopStatus.ACTIVE) {
      throw new NotFoundException('Piece not found');
    }
    const variant = await this.prisma.rentalItemVariant.findFirst({
      where: { id: variantId, itemId, isActive: true },
    });
    if (!variant || variant.quantity < 1) throw new NotFoundException('Size not found');
    return { item, variant };
  }

  private async load(id: string) {
    const booking = await this.prisma.rentalBooking.findUnique({
      where: { id },
      include: { shop: true },
    });
    if (!booking) throw new NotFoundException('Rental not found');
    return booking;
  }

  private async ownedByShop(user: AuthUser, id: string) {
    const booking = await this.load(id);
    if (booking.shop.ownerId !== user.id) throw new ForbiddenException('That is not your shop');
    return booking;
  }

  /**
   * One status move, conditional on the status it was checked in, so a
   * customer cancelling in the same second as the shop confirms cannot be
   * overwritten — the second writer is told to reload.
   */
  private async move(
    id: string,
    from: RentalBookingStatus[],
    data: Prisma.RentalBookingUpdateManyMutationInput,
  ) {
    const moved = await this.prisma.rentalBooking.updateMany({
      where: { id, status: { in: from } },
      data,
    });
    if (moved.count === 0) {
      const current = await this.prisma.rentalBooking.findUnique({ where: { id }, select: { status: true } });
      throw new ConflictException(
        current ? `A rental that is ${current.status} cannot move that way` : 'Rental not found',
      );
    }
    return this.prisma.rentalBooking.findUniqueOrThrow({
      where: { id },
      include: { ...BOOKING_INCLUDE, customer: true },
    });
  }

  private serialize(
    booking: Parameters<typeof serializeRentalBooking>[0],
    forShop = false,
  ) {
    return serializeRentalBooking(
      forShop ? booking : { ...booking, customer: null },
      this.availability.today(),
    );
  }

  private note(note?: string) {
    return note === undefined ? {} : { shopNote: note.trim() || null };
  }

  private refuse(reason: RangeRefusal): never {
    const status = reason === 'unavailable' ? ConflictException : BadRequestException;
    throw new status({ code: `RENTAL_${reason.toUpperCase()}`, message: REFUSALS[reason] });
  }

  private filterWhere(filter?: string, today = this.availability.today()): Prisma.RentalBookingWhereInput {
    switch (filter) {
      case 'upcoming':
        return {
          status: { in: [RentalBookingStatus.REQUESTED, RentalBookingStatus.CONFIRMED] },
          endDate: { gte: today },
        };
      case 'active':
        return { status: { in: [RentalBookingStatus.PICKED_UP, RentalBookingStatus.RETURNED] } };
      case 'past':
        return {
          status: {
            in: [
              RentalBookingStatus.COMPLETED,
              RentalBookingStatus.CANCELLED,
              RentalBookingStatus.DECLINED,
              RentalBookingStatus.NO_SHOW,
            ],
          },
        };
      /// What the shop has to act on now: requests, today's pickups, late
      /// returns, and pieces back and waiting to be checked.
      case 'attention':
        return {
          OR: [
            { status: RentalBookingStatus.REQUESTED },
            { status: RentalBookingStatus.CONFIRMED, startDate: { lte: today } },
            { status: RentalBookingStatus.PICKED_UP, endDate: { lte: today } },
            { status: RentalBookingStatus.RETURNED },
          ],
        };
      case undefined:
      case '':
        return {};
      default:
        return { status: filter as RentalBookingStatus };
    }
  }

  /** The instant the counter opens on the pickup day, for the notice window. */
  private pickupInstant(date: Date, opensAt: string): Date {
    const [hours, minutes] = opensAt.split(':').map(Number);
    return new Date(
      date.getTime() + ((hours * 60 + minutes) - this.availability.offsetMinutes) * 60_000,
    );
  }

  private async refreshRatings(tx: Prisma.TransactionClient, shopId: string, itemId: string) {
    const [shop, item] = await Promise.all([
      tx.rentalReview.aggregate({
        where: { shopId, status: ReviewStatus.APPROVED },
        _avg: { rating: true },
        _count: { _all: true },
      }),
      tx.rentalReview.aggregate({
        where: { itemId, status: ReviewStatus.APPROVED },
        _avg: { rating: true },
        _count: { _all: true },
      }),
    ]);
    await tx.rentalShop.update({
      where: { id: shopId },
      data: {
        rating: Number((shop._avg.rating ?? 0).toFixed(2)),
        reviewsCount: shop._count._all,
      },
    });
    await tx.rentalItem.update({
      where: { id: itemId },
      data: {
        rating: Number((item._avg.rating ?? 0).toFixed(2)),
        reviewsCount: item._count._all,
      },
    });
  }

  /** `RT-7K3Q9F` — read out at the counter, so no I, O, 0 or 1. */
  private reference(): string {
    const alphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
    let out = '';
    for (const byte of randomBytes(6)) out += alphabet[byte % alphabet.length];
    return `RT-${out}`;
  }

  private day(date: Date): string {
    return new Intl.DateTimeFormat('ar-SY', {
      weekday: 'long',
      day: 'numeric',
      month: 'long',
      timeZone: 'UTC',
    }).format(date);
  }

  private range(start: Date, end: Date): string {
    return start.getTime() === end.getTime()
      ? this.day(start)
      : `${this.day(start)} ← ${this.day(end)}`;
  }

  private async notify(userId: string, message: { title: string; body: string; bookingId: string }) {
    try {
      await this.notifications.dispatch(userId, {
        user_ids: [userId],
        channels: [NotificationChannel.IN_APP, NotificationChannel.PUSH],
        type: NotificationType.rental,
        title: message.title,
        body: message.body,
        payload: { rental_booking_id: message.bookingId },
        category: NotificationCategory.TRANSACTIONAL,
      });
    } catch (error) {
      this.logger.warn(`Rental notification failed: ${(error as Error).message}`);
    }
  }
}
