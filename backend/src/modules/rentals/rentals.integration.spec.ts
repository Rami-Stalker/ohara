import assert from 'node:assert/strict';
import test from 'node:test';
import type { ConfigService } from '@nestjs/config';
import {
  PrismaClient,
  RentalBookingStatus,
  RentalShopStatus,
  UserRole,
} from '@prisma/client';

import { PrismaService } from '../../prisma/prisma.service';
import { AuthUser } from '../../common/decorators/current-user.decorator';
import { NotificationsService } from '../notifications/notifications.service';
import { MediaService } from '../media/media.service';
import { ExchangeRateService } from '../pricing/exchange-rate.service';
import { RentalAvailabilityService } from './rental-availability.service';
import { RentalBookingsService } from './rental-bookings.service';
import { RentalShopsService } from './rental-shops.service';
import { addDays, formatDate, todayLocal } from './rental-dates';

/**
 * «تأجير الفساتين والأزياء» against the real database.
 *
 * The one rule that only Postgres can prove is that a piece is never lent
 * twice for the same day — a `FOR UPDATE` lock on the size row and an exact
 * per-day count under it. It is raced here with real connections. The rest is
 * the lifecycle a rental moves through, end to end.
 *
 * Commits and cleans up in `finally`: a race cannot live inside a rollback.
 */
const prisma = new PrismaClient();
let reachable = false;

test.before(async () => {
  try {
    await prisma.$queryRaw`SELECT 1`;
    reachable = true;
  } catch {
    reachable = false;
  }
});
test.after(() => prisma.$disconnect());

function dbTest(name: string, body: () => Promise<void>): void {
  test(name, async (t) => {
    if (!reachable) {
      t.skip('no database reachable');
      return;
    }
    await body();
  });
}

const sent: { userId: string; title: string }[] = [];
const notifications = {
  dispatch: async (userId: string, payload: { title: string }) => {
    sent.push({ userId, title: payload.title });
    return { queued: 1, recipients: 1, actor_id: '' };
  },
} as unknown as NotificationsService;

const config = {
  get: (key: string) =>
    ({
      'rentals.utcOffsetMinutes': 180,
      'rentals.requestExpiryHours': 48,
      'rentals.maxReschedules': 2,
      'rentals.pickupReminderLeadHours': 24,
      'rentals.returnReminderLeadHours': 24,
    })[key],
} as unknown as ConfigService;

const media = {
  assertOwnUploads: async () => undefined,
  markAttached: async () => 0,
  blurHashesFor: async () => new Map(),
} as unknown as MediaService;
const rates = { toSyp: async (money: unknown) => money } as unknown as ExchangeRateService;

function build() {
  const db = prisma as unknown as PrismaService;
  const availability = new RentalAvailabilityService(db, config);
  return {
    availability,
    shops: new RentalShopsService(db, rates, media, config),
    bookings: new RentalBookingsService(db, availability, notifications, config),
  };
}

const as = (id: string, role: UserRole = UserRole.CUSTOMER): AuthUser => ({
  id,
  phone: '+963900000000',
  role,
});

let sequence = 0;
const unique = (prefix: string) => `${prefix}-${Date.now().toString(36)}-${(sequence += 1)}`;

const today = () => todayLocal(new Date(), 180);
/** A local date `n` days from today, as the API takes it. */
const day = (n: number) => formatDate(addDays(today(), n));

async function users(count: number, role: UserRole = UserRole.CUSTOMER) {
  return Promise.all(
    Array.from({ length: count }, () =>
      prisma.user.create({
        data: { name: 'تجربة', username: unique('u'), phone: unique('+96394'), role },
      }),
    ),
  );
}

/**
 * A live shop open every day, one day of cleaning, and one dress in sizes 38
 * (×`quantity`) and 40 (×1). Built, not found, so it can never silently skip.
 */
async function world(options: { quantity?: number; instant?: boolean; buffer?: number } = {}) {
  const [owner] = await users(1, UserRole.SELLER);
  await prisma.user.update({ where: { id: owner.id }, data: { sellerVerifiedAt: new Date() } });
  const shop = await prisma.rentalShop.create({
    data: {
      ownerId: owner.id,
      name: 'بيت الفساتين',
      slug: unique('rental'),
      status: RentalShopStatus.ACTIVE,
      governorate: 'دمشق',
      city: 'دمشق',
      addressLine: 'الشعلان',
      closedWeekdays: [],
      leadDays: 1,
      horizonDays: 120,
      minRentalDays: 1,
      maxRentalDays: 7,
      cleaningBufferDays: options.buffer ?? 1,
      cancellationHours: 48,
      instantBooking: options.instant ?? false,
    },
  });
  const item = await prisma.rentalItem.create({
    data: {
      shopId: shop.id,
      title: 'فستان سهرة كحلي',
      category: 'EVENING_DRESS',
      price: '150000',
      priceSyp: '150000',
      basePeriodDays: 3,
      extraDayPrice: '30000',
      deposit: '200000',
      lateFeePerDay: '25000',
      variants: {
        create: [
          { size: '38', quantity: options.quantity ?? 1, sortOrder: 0 },
          { size: '40', quantity: 1, sortOrder: 1 },
        ],
      },
    },
    include: { variants: { orderBy: { sortOrder: 'asc' } } },
  });
  return {
    owner,
    shop,
    item,
    v38: item.variants[0],
    v40: item.variants[1],
    async cleanup(extra: string[] = []) {
      await prisma.rentalBooking.deleteMany({ where: { shopId: shop.id } });
      await prisma.rentalShop.deleteMany({ where: { id: shop.id } });
      await prisma.user.deleteMany({ where: { id: { in: [owner.id, ...extra] } } });
    },
  };
}

// ── The invariant ───────────────────────────────────────────────────────────

for (const quantity of [1, 2]) {
  dbTest(`five women race for ${quantity} unit(s) of a size on the same days`, async () => {
    const w = await world({ quantity });
    const racers = await users(5);
    try {
      const { bookings } = build();
      const results = await Promise.allSettled(
        racers.map((racer) =>
          bookings.book(as(racer.id), w.item.id, {
            variant_id: w.v38.id,
            start_date: day(10),
            end_date: day(12),
          }),
        ),
      );
      const won = results.filter((result) => result.status === 'fulfilled').length;
      const live = await prisma.rentalBooking.count({
        where: { variantId: w.v38.id, status: { in: [RentalBookingStatus.REQUESTED] } },
      });
      // The invariant itself: never more holders than units.
      assert.equal(live, quantity);
      assert.equal(won, quantity);
    } finally {
      await w.cleanup(racers.map((racer) => racer.id));
    }
  });
}

dbTest('cleaning days hold the piece after its return', async () => {
  const w = await world({ buffer: 2 });
  const [layla, maryam] = await users(2);
  try {
    const { bookings } = build();
    await bookings.book(as(layla.id), w.item.id, {
      variant_id: w.v38.id,
      start_date: day(10),
      end_date: day(12),
    });
    // Back on day 12, cleaning on 13 and 14: day 14 is not free, 15 is.
    await assert.rejects(
      bookings.book(as(maryam.id), w.item.id, {
        variant_id: w.v38.id,
        start_date: day(14),
        end_date: day(15),
      }),
      (error: { response?: { code?: string } }) => error.response?.code === 'RENTAL_UNAVAILABLE',
    );
    const next = await bookings.book(as(maryam.id), w.item.id, {
      variant_id: w.v38.id,
      start_date: day(15),
      end_date: day(16),
    });
    assert.equal(next.status, RentalBookingStatus.REQUESTED);
    // The other size was never touched.
    const quote = await bookings.quote(w.item.id, {
      variant_id: w.v40.id,
      start_date: day(10),
      end_date: day(12),
    });
    assert.equal(quote.available, true);
  } finally {
    await w.cleanup([layla.id, maryam.id]);
  }
});

dbTest('the calendar and the quote agree with the booking', async () => {
  const w = await world();
  const [layla] = await users(1);
  try {
    const { bookings, availability } = build();
    const quote = await bookings.quote(w.item.id, {
      variant_id: w.v38.id,
      start_date: day(10),
      end_date: day(14),
    });
    // Five days: the three-day price plus two extra days.
    assert.equal(quote.available, true);
    assert.equal(quote.rental_days, 5);
    assert.equal(quote.rental_price?.amount, '210000.0000');
    assert.equal(quote.deposit?.amount, '200000.0000');

    await bookings.book(as(layla.id), w.item.id, {
      variant_id: w.v38.id,
      start_date: day(10),
      end_date: day(14),
    });
    const calendar = await availability.calendar(w.item.id, day(9), 8);
    const size38 = calendar.variants.find((variant) => variant.size === '38')!;
    // Free on day 9, held 10–15 (14 + one cleaning day).
    assert.deepEqual(size38.free, [1, 0, 0, 0, 0, 0, 0, 1]);
    assert.equal(calendar.days[0].can_start, true);

    const after = await bookings.quote(w.item.id, {
      variant_id: w.v38.id,
      start_date: day(12),
      end_date: day(13),
    });
    assert.equal(after.available, false);
    assert.equal(after.reason, 'unavailable');
  } finally {
    await w.cleanup([layla.id]);
  }
});

dbTest('a range the shop does not offer is refused with its reason', async () => {
  const w = await world();
  const [layla] = await users(1);
  try {
    const { bookings } = build();
    const tryRange = (start: string, end: string) =>
      bookings
        .book(as(layla.id), w.item.id, { variant_id: w.v38.id, start_date: start, end_date: end })
        .then(
          () => 'booked',
          (error: { response?: { code?: string } }) => error.response?.code,
        );
    assert.equal(await tryRange(day(0), day(1)), 'RENTAL_TOO_SOON');
    assert.equal(await tryRange(day(10), day(20)), 'RENTAL_TOO_LONG');
    assert.equal(await tryRange(day(12), day(10)), 'RENTAL_INVALID_DATES');
    assert.equal(await tryRange(day(200), day(201)), 'RENTAL_BEYOND_HORIZON');

    await prisma.rentalClosure.create({
      data: { shopId: w.shop.id, date: addDays(today(), 30) },
    });
    assert.equal(await tryRange(day(30), day(31)), 'RENTAL_PICKUP_DAY_CLOSED');
    assert.equal(await tryRange(day(28), day(30)), 'RENTAL_RETURN_DAY_CLOSED');
  } finally {
    await w.cleanup([layla.id]);
  }
});

// ── The lifecycle ───────────────────────────────────────────────────────────

dbTest('request → confirm → collect → return late → close with a deduction → review', async () => {
  const w = await world();
  const [layla] = await users(1);
  try {
    const { bookings, shops } = build();
    const shopUser = as(w.owner.id, UserRole.SELLER);
    const booked = await bookings.book(as(layla.id), w.item.id, {
      variant_id: w.v38.id,
      start_date: day(5),
      end_date: day(7),
    });
    assert.equal(booked.status, RentalBookingStatus.REQUESTED);
    assert.equal(booked.can_cancel, true);

    const confirmed = await bookings.confirm(shopUser, booked.id, {});
    assert.equal(confirmed.status, RentalBookingStatus.CONFIRMED);

    // Not before the pickup day.
    await assert.rejects(
      bookings.pickedUp(shopUser, booked.id, {}),
      (error: { response?: { code?: string } }) => error.response?.code === 'RENTAL_NOT_STARTED',
    );

    // Move the rental into the past, as time would, to walk the rest of it.
    await prisma.rentalBooking.update({
      where: { id: booked.id },
      data: {
        startDate: addDays(today(), -5),
        endDate: addDays(today(), -3),
        blockedUntil: addDays(today(), -2),
      },
    });
    const out = await bookings.pickedUp(shopUser, booked.id, {});
    assert.equal(out.status, RentalBookingStatus.PICKED_UP);
    assert.equal(out.is_overdue, true);

    const back = await bookings.returned(shopUser, booked.id, {});
    assert.equal(back.late_days, 3);
    assert.equal(back.late_fee.amount, '75000.0000');

    // A deduction needs a reason, and cannot exceed the deposit.
    await assert.rejects(
      bookings.complete(shopUser, booked.id, { deposit_deduction: 50000 }),
      /Say why/,
    );
    await assert.rejects(
      bookings.complete(shopUser, booked.id, {
        deposit_deduction: 999999,
        deduction_reason: 'x',
      }),
      /more than the deposit/,
    );
    const closed = await bookings.complete(shopUser, booked.id, {
      deposit_deduction: 50000,
      deduction_reason: 'بقعة على الذيل',
    });
    assert.equal(closed.status, RentalBookingStatus.COMPLETED);
    assert.equal(closed.deposit_refund?.amount, '150000.0000');
    assert.equal(closed.can_review, true);

    const review = await bookings.review(as(layla.id), booked.id, {
      rating: 5,
      fit: 'small',
      body: 'تجنن',
    });
    assert.equal(review.verified, true);
    const item = await shops.item(w.item.id);
    assert.equal(item.reviews_count, 1);
    assert.deepEqual(item.fit_summary, { small: 1 });

    // One review per rental.
    await assert.rejects(bookings.review(as(layla.id), booked.id, { rating: 1 }), /already reviewed/);
  } finally {
    await w.cleanup([layla.id]);
  }
});

dbTest('only the two parties can read or move a rental', async () => {
  const w = await world();
  const [layla, stranger] = await users(2);
  const other = await world();
  try {
    const { bookings } = build();
    const booked = await bookings.book(as(layla.id), w.item.id, {
      variant_id: w.v38.id,
      start_date: day(5),
      end_date: day(6),
    });
    await assert.rejects(bookings.detail(as(stranger.id), booked.id), /not your rental/);
    await assert.rejects(bookings.cancel(as(stranger.id), booked.id, {}), /not your rental/);
    // Another shop's owner cannot confirm it.
    await assert.rejects(
      bookings.confirm(as(other.owner.id, UserRole.SELLER), booked.id, {}),
      /not your shop/,
    );
    // Her own copy does not carry her contact block; the shop's does.
    assert.equal((await bookings.detail(as(layla.id), booked.id)).customer, null);
    assert.ok((await bookings.detail(as(w.owner.id, UserRole.SELLER), booked.id)).customer);
    // And a shop cannot rent from itself.
    await assert.rejects(
      bookings.book(as(w.owner.id, UserRole.SELLER), w.item.id, {
        variant_id: w.v38.id,
        start_date: day(20),
        end_date: day(21),
      }),
      /own shop/,
    );
  } finally {
    await w.cleanup([layla.id, stranger.id]);
    await other.cleanup();
  }
});

dbTest('a move frees the old days and holds the new ones, in one step', async () => {
  const w = await world({ instant: true });
  const [layla, maryam] = await users(2);
  try {
    const { bookings } = build();
    const booked = await bookings.book(as(layla.id), w.item.id, {
      variant_id: w.v38.id,
      start_date: day(10),
      end_date: day(11),
    });
    assert.equal(booked.status, RentalBookingStatus.CONFIRMED); // instant shop
    const moved = await bookings.reschedule(as(layla.id), booked.id, {
      start_date: day(20),
      end_date: day(22),
    });
    assert.equal(moved.start_date, day(20));
    assert.equal(moved.rental_days, 3);
    // The old days are free for somebody else now.
    const taken = await bookings.book(as(maryam.id), w.item.id, {
      variant_id: w.v38.id,
      start_date: day(10),
      end_date: day(11),
    });
    assert.ok(taken.id);
    // And she cannot move onto days she does not hold.
    await assert.rejects(
      bookings.reschedule(as(layla.id), booked.id, { start_date: day(10), end_date: day(11) }),
      (error: { response?: { code?: string } }) => error.response?.code === 'RENTAL_UNAVAILABLE',
    );
  } finally {
    await w.cleanup([layla.id, maryam.id]);
  }
});

dbTest('a shop cannot shrink a size below what is already promised', async () => {
  const w = await world({ quantity: 2 });
  const [layla, maryam] = await users(2);
  try {
    const { bookings, shops } = build();
    for (const user of [layla, maryam]) {
      await bookings.book(as(user.id), w.item.id, {
        variant_id: w.v38.id,
        start_date: day(10),
        end_date: day(11),
      });
    }
    const edit = (quantity: number, includeForty = true) =>
      shops.upsertItem(as(w.owner.id, UserRole.SELLER), w.item.id, {
        title: 'فستان سهرة كحلي',
        category: 'EVENING_DRESS',
        price: 150000,
        variants: [
          { id: w.v38.id, size: '38', quantity },
          ...(includeForty ? [{ id: w.v40.id, size: '40', quantity: 1 }] : []),
        ],
      });
    await assert.rejects(edit(1), (error: { response?: { code?: string } }) =>
      error.response?.code === 'RENTAL_SIZE_COMMITTED',
    );
    // Dropping the untouched size retires it rather than deleting it.
    const saved = await edit(3, false);
    const forty = saved.variants.find((variant) => variant.size === '40');
    assert.equal(forty?.is_active, false);
    assert.equal(saved.variants.find((variant) => variant.size === '38')?.quantity, 3);
  } finally {
    await w.cleanup([layla.id, maryam.id]);
  }
});

dbTest("one shop cannot edit another shop's piece", async () => {
  const mine = await world();
  const theirs = await world();
  try {
    await assert.rejects(
      build().shops.upsertItem(as(mine.owner.id, UserRole.SELLER), theirs.item.id, {
        title: 'مأخوذ',
        category: 'OTHER',
        price: 1,
        variants: [{ size: 'S', quantity: 1 }],
      }),
      /Piece not found/,
    );
  } finally {
    await mine.cleanup();
    await theirs.cleanup();
  }
});

dbTest('publishing a shop waits for approval', async () => {
  const [pending] = await users(1, UserRole.SELLER);
  try {
    const { shops } = build();
    const base = { name: 'محل جديد', governorate: 'حمص', city: 'حمص', address_line: 'الحمرا' };
    const draft = await shops.upsert(as(pending.id, UserRole.SELLER), base);
    assert.equal(draft?.status, RentalShopStatus.DRAFT);
    await assert.rejects(
      shops.upsert(as(pending.id, UserRole.SELLER), { ...base, status: RentalShopStatus.ACTIVE }),
      (error: { response?: { code?: string } }) => error.response?.code === 'BUSINESS_NOT_VERIFIED',
    );
  } finally {
    await prisma.rentalShop.deleteMany({ where: { ownerId: pending.id } });
    await prisma.user.deleteMany({ where: { id: pending.id } });
  }
});

// ── The sweeps ──────────────────────────────────────────────────────────────

dbTest('the sweeps are idempotent: expiry, reminders, overdue, uncollected', async () => {
  const w = await world({ quantity: 4 });
  const customers = await users(4);
  try {
    const { bookings } = build();
    const make = async (index: number, start: number, end: number) =>
      bookings.book(as(customers[index].id), w.item.id, {
        variant_id: w.v38.id,
        start_date: day(start),
        end_date: day(end),
      });

    // 0: a request nobody answered for three days.
    const stale = await make(0, 10, 11);
    await prisma.rentalBooking.update({
      where: { id: stale.id },
      data: { createdAt: new Date(Date.now() - 72 * 3_600_000) },
    });
    // 1: confirmed, pickup tomorrow.
    const tomorrow = await make(1, 1, 2);
    await prisma.rentalBooking.update({
      where: { id: tomorrow.id },
      data: { status: RentalBookingStatus.CONFIRMED },
    });
    // 2: out with her and two days late.
    const late = await make(2, 20, 21);
    await prisma.rentalBooking.update({
      where: { id: late.id },
      data: {
        status: RentalBookingStatus.PICKED_UP,
        startDate: addDays(today(), -5),
        endDate: addDays(today(), -2),
        blockedUntil: addDays(today(), -1),
      },
    });
    // 3: confirmed for days now past, never collected.
    const never = await make(3, 30, 31);
    await prisma.rentalBooking.update({
      where: { id: never.id },
      data: {
        status: RentalBookingStatus.CONFIRMED,
        startDate: addDays(today(), -4),
        endDate: addDays(today(), -3),
        blockedUntil: addDays(today(), -2),
      },
    });

    for (let pass = 0; pass < 2; pass += 1) {
      sent.length = 0;
      const expired = await bookings.expireRequests();
      const reminders = await bookings.sendReminders();
      const overdue = await bookings.notifyOverdue();
      const uncollected = await bookings.closeUncollected();
      if (pass === 0) {
        assert.ok(expired >= 1);
        assert.ok(reminders.pickups >= 1);
        assert.ok(overdue >= 1);
        assert.ok(uncollected >= 1);
      }
      if (pass === 1) {
        // The second pass finds nothing of ours left to do.
        const ours = sent.filter((message) =>
          customers.some((customer) => customer.id === message.userId),
        );
        assert.equal(ours.length, 0, JSON.stringify(ours));
      }
    }

    const states = await prisma.rentalBooking.findMany({
      where: { id: { in: [stale.id, never.id] } },
      select: { id: true, status: true, cancelledBy: true },
    });
    assert.equal(states.find((row) => row.id === stale.id)?.status, RentalBookingStatus.CANCELLED);
    assert.equal(states.find((row) => row.id === stale.id)?.cancelledBy, 'SYSTEM');
    assert.equal(states.find((row) => row.id === never.id)?.status, RentalBookingStatus.NO_SHOW);
  } finally {
    await w.cleanup(customers.map((customer) => customer.id));
  }
});

dbTest('the directory finds a dress free in her size for her dates', async () => {
  const w = await world();
  const [layla] = await users(1);
  const tag = unique('فستان');
  try {
    await prisma.rentalItem.update({ where: { id: w.item.id }, data: { title: tag } });
    const { bookings, shops } = build();
    const search = (size: string) =>
      shops.listItems(
        Object.assign(new (class { page = 1; limit = 20; skip = 0 })(), {
          q: tag,
          size,
          start_date: day(10),
          end_date: day(11),
        }) as never,
      );
    assert.equal((await search('38')).data.length, 1);
    await bookings.book(as(layla.id), w.item.id, {
      variant_id: w.v38.id,
      start_date: day(10),
      end_date: day(11),
    });
    // Size 38 is gone for those days; size 40 is not.
    assert.equal((await search('38')).data.length, 0);
    assert.equal((await search('40')).data.length, 1);
  } finally {
    await w.cleanup([layla.id]);
  }
});
