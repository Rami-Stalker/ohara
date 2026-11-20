import assert from 'node:assert/strict';
import test from 'node:test';
import type { ConfigService } from '@nestjs/config';
import {
  AppointmentStatus,
  PrismaClient,
  SalonServiceLocation,
  SalonStatus,
  UserRole,
} from '@prisma/client';

import { PrismaService } from '../../prisma/prisma.service';
import { AuthUser } from '../../common/decorators/current-user.decorator';
import { NotificationsService } from '../notifications/notifications.service';
import { MediaService } from '../media/media.service';
import { ExchangeRateService } from '../pricing/exchange-rate.service';
import { AppointmentsService } from './appointments.service';
import { SalonAvailabilityService } from './salon-availability.service';
import { SalonsService } from './salons.service';

/**
 * The salon rules added after the first release, against the real database:
 * an atomic reschedule, a menu nobody else can edit, publishing behind
 * approval, and the directory's price sort actually sorting.
 *
 * Commits and cleans up, like `salons.integration.spec.ts`, because the
 * reschedule race needs two real connections.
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

const notifications = {
  dispatch: async () => ({ queued: 0, recipients: 0, actor_id: '' }),
} as unknown as NotificationsService;

const config = {
  get: (key: string) =>
    ({
      'salons.utcOffsetMinutes': 180,
      'salons.reminderLeadMinutes': 720,
      'salons.autoCompleteAfterHours': 24,
      'salons.maxReschedules': 2,
    })[key],
} as unknown as ConfigService;

/** The media rules are `MediaService`'s own spec's business; here, a pass. */
const media = {
  assertOwnUploads: async () => undefined,
  markAttached: async () => 0,
  blurHashesFor: async () => new Map(),
} as unknown as MediaService;

/** Every menu here is in SYP, so conversion is the identity. */
const rates = {
  toSyp: async (money: unknown) => money,
} as unknown as ExchangeRateService;

function build() {
  const db = prisma as unknown as PrismaService;
  const availability = new SalonAvailabilityService(db, config);
  return {
    availability,
    salons: new SalonsService(db, rates, media),
    appointments: new AppointmentsService(db, availability, notifications, config),
  };
}

const as = (id: string, role: UserRole = UserRole.CUSTOMER): AuthUser => ({
  id,
  phone: '+963900000000',
  role,
});

let sequence = 0;
const unique = (prefix: string) =>
  `${prefix}-${Date.now().toString(36)}-${(sequence += 1)}`;

async function salonFor(
  ownerId: string,
  options: { capacity?: number; name?: string; price?: string } = {},
) {
  const salon = await prisma.salon.create({
    data: {
      ownerId,
      name: options.name ?? 'صالون الاختبار',
      slug: unique('salon'),
      status: SalonStatus.ACTIVE,
      governorate: 'دمشق',
      city: 'دمشق',
      addressLine: 'شارع الاختبار',
      slotMinutes: 60,
      leadMinutes: 0,
      horizonDays: 30,
      concurrentCapacity: options.capacity ?? 1,
      hours: {
        create: Array.from({ length: 7 }, (_, weekday) => ({
          weekday,
          isClosed: false,
          opensAt: '09:00',
          closesAt: '21:00',
        })),
      },
    },
  });
  const service = await prisma.salonService.create({
    data: {
      salonId: salon.id,
      name: 'تصفيف',
      category: 'HAIR',
      price: options.price ?? '100000',
      priceSyp: options.price ?? '100000',
      durationMinutes: 60,
      location: SalonServiceLocation.IN_SALON,
    },
  });
  return { salon, service };
}

async function users(count: number, role: UserRole = UserRole.CUSTOMER) {
  return Promise.all(
    Array.from({ length: count }, () =>
      prisma.user.create({
        data: {
          name: 'تجربة',
          username: unique('u'),
          phone: unique('+96393'),
          role,
        },
      }),
    ),
  );
}

async function cleanup(userIds: string[]) {
  await prisma.appointment.deleteMany({
    where: { salon: { ownerId: { in: userIds } } },
  });
  await prisma.salon.deleteMany({ where: { ownerId: { in: userIds } } });
  await prisma.user.deleteMany({ where: { id: { in: userIds } } });
}

function tomorrowAt(hour: number): Date {
  const offset = 180;
  const local = new Date(Date.now() + offset * 60_000);
  const day = Date.UTC(
    local.getUTCFullYear(),
    local.getUTCMonth(),
    local.getUTCDate() + 1,
  );
  return new Date(day + (hour * 60 - offset) * 60_000);
}

// ── Reschedule ──────────────────────────────────────────────────────────────

dbTest('a reschedule frees the old hour and holds the new one', async () => {
  const [owner] = await users(1, UserRole.SELLER);
  const [layla, maryam] = await users(2);
  try {
    const { salon, service } = await salonFor(owner.id);
    const { appointments } = build();

    const booked = await appointments.book(as(layla.id), salon.id, {
      service_id: service.id,
      starts_at: tomorrowAt(10).toISOString(),
    });
    await appointments.confirm(as(owner.id, UserRole.SELLER), booked.id, {});

    const moved = await appointments.reschedule(as(layla.id), booked.id, {
      starts_at: tomorrowAt(12).toISOString(),
    });
    assert.equal(moved.starts_at, tomorrowAt(12).toISOString());
    // The salon agreed to ten o'clock, not to noon.
    assert.equal(moved.status, AppointmentStatus.PENDING);
    assert.equal(moved.reschedule_count, 1);

    // Ten o'clock is free again: somebody else can take it.
    const taken = await appointments.book(as(maryam.id), salon.id, {
      service_id: service.id,
      starts_at: tomorrowAt(10).toISOString(),
    });
    assert.equal(taken.status, AppointmentStatus.PENDING);

    // …and noon is not.
    await assert.rejects(
      appointments.book(as(maryam.id), salon.id, {
        service_id: service.id,
        starts_at: tomorrowAt(12).toISOString(),
      }),
      /no longer available|just been taken/,
    );
  } finally {
    await cleanup([owner.id, layla.id, maryam.id]);
  }
});

dbTest('two bookings racing to move into one free hour: one wins', async () => {
  const [owner] = await users(1, UserRole.SELLER);
  const racers = await users(4);
  try {
    const { salon, service } = await salonFor(owner.id, { capacity: 2 });
    const { appointments } = build();
    // Four bookings across two hours, filling both chairs of each.
    const booked = [];
    for (const [index, racer] of racers.entries()) {
      booked.push(
        await appointments.book(as(racer.id), salon.id, {
          service_id: service.id,
          starts_at: tomorrowAt(index < 2 ? 10 : 11).toISOString(),
        }),
      );
    }

    const results = await Promise.allSettled(
      booked.map((appointment, index) =>
        appointments.reschedule(as(racers[index].id), appointment.id, {
          starts_at: tomorrowAt(15).toISOString(),
        }),
      ),
    );
    assert.ok(results.some((result) => result.status === 'fulfilled'));

    const atThree = await prisma.appointment.count({
      where: {
        salonId: salon.id,
        status: { in: [AppointmentStatus.PENDING, AppointmentStatus.CONFIRMED] },
        startsAt: tomorrowAt(15),
      },
    });
    // The invariant, whatever the interleaving: never more than two chairs.
    assert.ok(atThree <= 2, `${atThree} women in two chairs`);
    const live = await prisma.appointment.count({
      where: {
        salonId: salon.id,
        status: { in: [AppointmentStatus.PENDING, AppointmentStatus.CONFIRMED] },
      },
    });
    // Nobody lost her booking to a failed move.
    assert.equal(live, 4);
  } finally {
    await cleanup([owner.id, ...racers.map((racer) => racer.id)]);
  }
});

dbTest('she may move one booking only so many times', async () => {
  const [owner] = await users(1, UserRole.SELLER);
  const [layla] = await users(1);
  try {
    const { salon, service } = await salonFor(owner.id);
    const { appointments } = build();
    const booked = await appointments.book(as(layla.id), salon.id, {
      service_id: service.id,
      starts_at: tomorrowAt(10).toISOString(),
    });
    await appointments.reschedule(as(layla.id), booked.id, {
      starts_at: tomorrowAt(11).toISOString(),
    });
    await appointments.reschedule(as(layla.id), booked.id, {
      starts_at: tomorrowAt(12).toISOString(),
    });
    await assert.rejects(
      appointments.reschedule(as(layla.id), booked.id, {
        starts_at: tomorrowAt(13).toISOString(),
      }),
      (error: { response?: { code?: string } }) =>
        error.response?.code === 'RESCHEDULE_LIMIT',
    );
    // The salon itself is not limited: it is the one keeping the calendar.
    const bySalon = await appointments.reschedule(
      as(owner.id, UserRole.SELLER),
      booked.id,
      { starts_at: tomorrowAt(14).toISOString() },
    );
    assert.equal(bySalon.status, AppointmentStatus.CONFIRMED);
  } finally {
    await cleanup([owner.id, layla.id]);
  }
});

dbTest('a salon owner cannot book a chair in her own salon', async () => {
  const [owner] = await users(1, UserRole.SELLER);
  try {
    const { salon, service } = await salonFor(owner.id);
    await assert.rejects(
      build().appointments.book(as(owner.id, UserRole.SELLER), salon.id, {
        service_id: service.id,
        starts_at: tomorrowAt(10).toISOString(),
      }),
      /own salon/,
    );
  } finally {
    await cleanup([owner.id]);
  }
});

// ── The menu and the directory ──────────────────────────────────────────────

dbTest("one salon cannot edit another salon's service", async () => {
  const [mine, theirs] = await users(2, UserRole.SELLER);
  try {
    await salonFor(mine.id);
    const { service } = await salonFor(theirs.id);
    await assert.rejects(
      build().salons.upsertService(as(mine.id, UserRole.SELLER), service.id, {
        name: 'مأخوذ',
        category: 'HAIR',
        price: 1,
        duration_minutes: 30,
      }),
      /Service not found/,
    );
    const untouched = await prisma.salonService.findUniqueOrThrow({
      where: { id: service.id },
    });
    assert.equal(untouched.name, 'تصفيف');
    assert.notEqual(untouched.salonId, undefined);
  } finally {
    await cleanup([mine.id, theirs.id]);
  }
});

dbTest('publishing waits for approval; a draft does not', async () => {
  const [pending] = await users(1, UserRole.SELLER);
  try {
    const { salons } = build();
    const base = {
      name: 'صالون جديد',
      governorate: 'حلب',
      city: 'حلب',
      address_line: 'شارع النيل',
    };
    const draft = await salons.upsert(as(pending.id, UserRole.SELLER), base);
    assert.equal(draft?.status, SalonStatus.DRAFT);

    await assert.rejects(
      salons.upsert(as(pending.id, UserRole.SELLER), {
        ...base,
        status: SalonStatus.ACTIVE,
      }),
      (error: { response?: { code?: string } }) =>
        error.response?.code === 'BUSINESS_NOT_VERIFIED',
    );

    await prisma.user.update({
      where: { id: pending.id },
      data: { sellerVerifiedAt: new Date() },
    });
    const live = await salons.upsert(as(pending.id, UserRole.SELLER), {
      ...base,
      status: SalonStatus.ACTIVE,
    });
    assert.equal(live?.status, SalonStatus.ACTIVE);
  } finally {
    await cleanup([pending.id]);
  }
});

dbTest('a suspended salon cannot publish itself again', async () => {
  const [owner] = await users(1, UserRole.SELLER);
  try {
    await prisma.user.update({
      where: { id: owner.id },
      data: { sellerVerifiedAt: new Date() },
    });
    const { salon } = await salonFor(owner.id);
    await build().salons.setStatusAsStaff(salon.id, {
      status: SalonStatus.SUSPENDED,
    });
    const after = await build().salons.upsert(as(owner.id, UserRole.SELLER), {
      name: 'صالون الاختبار',
      governorate: 'دمشق',
      city: 'دمشق',
      address_line: 'شارع الاختبار',
      status: SalonStatus.ACTIVE,
    });
    assert.equal(after?.status, SalonStatus.SUSPENDED);
  } finally {
    await cleanup([owner.id]);
  }
});

dbTest('«الأرخص أولاً» orders salons by their cheapest service', async () => {
  const owners = await users(3, UserRole.SELLER);
  const tag = unique('سعر');
  try {
    const { salons } = build();
    const prices = ['300000', '50000', '120000'];
    for (const [index, owner] of owners.entries()) {
      const { salon } = await salonFor(owner.id, {
        name: `${tag} ${index}`,
        price: prices[index],
      });
      // Through the service, so the roll-up is maintained as in production.
      await salons.upsertService(as(owner.id, UserRole.SELLER), null, {
        name: 'إضافي',
        category: 'NAILS',
        price: Number(prices[index]) * 2,
        duration_minutes: 30,
      });
      assert.ok(salon.id);
    }

    const page = await salons.list(
      Object.assign(new (class { page = 1; limit = 20; skip = 0 })(), {
        q: tag,
        sort: 'price_asc',
      }) as never,
    );
    const order = page.data.map((card) => card.price_from_syp);
    assert.deepEqual(order, [50000, 120000, 300000]);

    const descending = await salons.list(
      Object.assign(new (class { page = 1; limit = 20; skip = 0 })(), {
        q: tag,
        sort: 'price_desc',
      }) as never,
    );
    assert.deepEqual(
      descending.data.map((card) => card.price_from_syp),
      [300000, 120000, 50000],
    );
  } finally {
    await cleanup(owners.map((owner) => owner.id));
  }
});

dbTest('publishing with only the required fields does not wipe the rest', async () => {
  const [owner] = await users(1, UserRole.SELLER);
  try {
    await prisma.user.update({ where: { id: owner.id }, data: { sellerVerifiedAt: new Date() } });
    const { salons } = build();
    const base = { name: 'صالون كامل', governorate: 'دمشق', city: 'دمشق', address_line: 'المزة' };
    await salons.upsert(as(owner.id, UserRole.SELLER), {
      ...base,
      tagline: 'تسريحات العرايس',
      about: 'منذ ٢٠١٠',
      phone: '0933000000',
      logo_url: 'https://example.test/logo.jpg',
    });
    // The workspace's one-tap «انشري» sends the four required fields only.
    const live = await salons.upsert(as(owner.id, UserRole.SELLER), {
      ...base,
      status: SalonStatus.ACTIVE,
    });
    assert.equal(live?.status, SalonStatus.ACTIVE);
    assert.equal(live?.tagline, 'تسريحات العرايس');
    assert.equal(live?.about, 'منذ ٢٠١٠');
    assert.equal(live?.phone, '0933000000');
    assert.equal(live?.logo_url, 'https://example.test/logo.jpg');
    // An empty string is how a field is cleared on purpose.
    const cleared = await salons.upsert(as(owner.id, UserRole.SELLER), { ...base, tagline: '' });
    assert.equal(cleared?.tagline, null);
  } finally {
    await cleanup([owner.id]);
  }
});
