import * as bcrypt from 'bcryptjs';
import {
  Prisma,
  RentalBookingStatus,
  RentalCategory,
  RentalShopStatus,
  SalonServiceCategory,
  SalonStatus,
  SellerLevel,
  SellerVerificationStatus,
  UserRole,
  BusinessKind,
} from '@prisma/client';
import { DemoContext } from './context';

/**
 * One salon and one rental shop, run by accounts whose business kind opens
 * the salon app and the rental shop app — so both apps, both directories and
 * both booking flows have something real to show after `db:seed`.
 *
 * Seeded last, after the boutiques have been read back as catalogue sellers:
 * these two accounts are SELLERs too, and must not be handed a catalogue.
 * Deterministic: fixed phones, fixed names, dates relative to today.
 */

const PASSWORD = 'Seller123!';
const SALON_PHONE = '+963935000101';
const RENTAL_PHONE = '+963936000101';
const OFFSET_MS = 180 * 60_000;

/** A local calendar date `n` days from today, as a UTC midnight. */
function day(n: number): Date {
  const local = new Date(Date.now() + OFFSET_MS);
  return new Date(
    Date.UTC(local.getUTCFullYear(), local.getUTCMonth(), local.getUTCDate() + n),
  );
}

/** Tomorrow-ish at a local hour, as an instant. */
function at(dayOffset: number, hour: number): Date {
  return new Date(day(dayOffset).getTime() + hour * 3_600_000 - OFFSET_MS);
}

const photo = (topic: string, lock: number) =>
  `https://loremflickr.com/900/1125/${encodeURIComponent(topic)}/all?lock=${lock}`;

async function owner(
  ctx: DemoContext,
  hash: string,
  input: { name: string; username: string; phone: string; kind: BusinessKind; business: string },
) {
  const verifiedAt = day(-120);
  const user = await ctx.prisma.user.create({
    data: {
      name: input.name,
      username: input.username,
      phone: input.phone,
      passwordHash: hash,
      passwordSetAt: new Date(),
      role: UserRole.SELLER,
      businessKind: input.kind,
      location: 'دمشق، سوريا',
      isVerified: true,
      phoneVerifiedAt: verifiedAt,
      declaredFemale: true,
      declaredFemaleAt: verifiedAt,
      sellerLevel: SellerLevel.VERIFIED,
      sellerVerifiedAt: verifiedAt,
      profileIsPublic: true,
      profilePublicSince: verifiedAt,
      createdAt: day(-150),
    },
  });
  const role = await ctx.prisma.role.findUnique({ where: { name: UserRole.SELLER } });
  if (role) {
    await ctx.prisma.userRoleAssignment.create({ data: { userId: user.id, roleId: role.id } });
  }
  await ctx.prisma.sellerVerification.create({
    data: {
      userId: user.id,
      status: SellerVerificationStatus.APPROVED,
      businessName: input.business,
      legalName: input.name,
      businessCategory: input.kind === BusinessKind.SALON ? 'صالون' : 'تأجير فساتين',
      storeDescription: input.business,
      contactPhone: input.phone,
      businessAddress: 'دمشق - المزة',
      commercialRegistration: `CR-${input.username.toUpperCase()}`,
      documentUrls: [`https://example.com/docs/${input.username}.pdf`],
      shippingMethods: [],
      productCategories: [],
      reviewedBy: ctx.adminId,
      reviewedAt: verifiedAt,
      submittedAt: day(-140),
    },
  });
  return user;
}

export async function seedBusinesses(ctx: DemoContext): Promise<{ salon: string; rental: string }> {
  const prisma = ctx.prisma;
  const hash = await bcrypt.hash(PASSWORD, 12);
  const customers = ctx.customers.slice(0, 4);

  // ── The salon ───────────────────────────────────────────────────────────
  const salonOwner = await owner(ctx, hash, {
    name: 'لمى الحسن',
    username: 'lama_salon',
    phone: SALON_PHONE,
    kind: BusinessKind.SALON,
    business: 'صالون لمسة',
  });
  const salon = await prisma.salon.create({
    data: {
      ownerId: salonOwner.id,
      name: 'صالون لمسة',
      slug: 'lamsa-salon',
      tagline: 'تسريحات العرائس والمناسبات',
      about: 'صالون نسائي بالمزة منذ ٢٠١٢. تسريح، مكياج، أظافر، وباقات العرائس.',
      status: SalonStatus.ACTIVE,
      governorate: 'دمشق',
      city: 'دمشق',
      district: 'المزة',
      addressLine: 'شارع الشيخ سعد، بناء ١٢',
      landmark: 'مقابل صيدلية الشفاء',
      phone: SALON_PHONE,
      logoUrl: photo('salon,beauty', 101),
      coverUrl: photo('hair,salon', 102),
      concurrentCapacity: 2,
      homeService: true,
      homeServiceFee: new Prisma.Decimal(25000),
      isFeatured: true,
      hours: {
        create: Array.from({ length: 7 }, (_, weekday) => ({
          weekday,
          isClosed: weekday === 5,
          opensAt: '10:00',
          closesAt: '20:00',
          breakStartsAt: '14:00',
          breakEndsAt: '15:00',
        })),
      },
      media: {
        create: [103, 104, 105].map((lock, sortOrder) => ({
          url: photo('hairstyle', lock),
          sortOrder,
        })),
      },
    },
  });
  const menu: [string, SalonServiceCategory, number, number, boolean][] = [
    ['قص وتصفيف', SalonServiceCategory.HAIR, 60000, 60, false],
    ['صبغة كاملة', SalonServiceCategory.HAIR, 180000, 120, false],
    ['مانيكير وباديكير', SalonServiceCategory.NAILS, 75000, 60, true],
    ['مكياج سهرة', SalonServiceCategory.MAKEUP, 150000, 60, true],
    ['باقة العروس', SalonServiceCategory.BRIDAL, 900000, 240, false],
  ];
  const services = [];
  for (const [index, [name, category, price, minutes, home]] of menu.entries()) {
    services.push(
      await prisma.salonService.create({
        data: {
          salonId: salon.id,
          name,
          category,
          price: new Prisma.Decimal(price),
          priceSyp: new Prisma.Decimal(price),
          durationMinutes: minutes,
          bufferMinutes: 15,
          location: home ? 'BOTH' : 'IN_SALON',
          isPackage: category === SalonServiceCategory.BRIDAL,
          sortOrder: index,
        },
      }),
    );
  }
  const appointments: [number, number, number, 'PENDING' | 'CONFIRMED' | 'COMPLETED'][] = [
    [0, 1, 11, 'PENDING'],
    [1, 2, 16, 'CONFIRMED'],
    [2, -6, 12, 'COMPLETED'],
    [3, -12, 17, 'COMPLETED'],
  ];
  for (const [index, [serviceIndex, dayOffset, hour, status]] of appointments.entries()) {
    const customer = customers[index % customers.length];
    if (!customer) break;
    const service = services[serviceIndex];
    const startsAt = at(dayOffset, hour);
    const appointment = await prisma.appointment.create({
      data: {
        reference: `RM-DEMO${index + 2}`,
        salonId: salon.id,
        customerId: customer.id,
        serviceId: service.id,
        status,
        startsAt,
        endsAt: new Date(startsAt.getTime() + (service.durationMinutes + 15) * 60_000),
        serviceName: service.name,
        durationMinutes: service.durationMinutes,
        price: service.price,
        confirmedAt: status === 'PENDING' ? null : day(dayOffset - 1),
        completedAt: status === 'COMPLETED' ? startsAt : null,
      },
    });
    if (status === 'COMPLETED') {
      await prisma.salonReview.create({
        data: {
          appointmentId: appointment.id,
          salonId: salon.id,
          userId: customer.id,
          rating: index === 2 ? 5 : 4,
          body: index === 2 ? 'إيدها خفيفة والنتيجة متل ما بدي تماماً.' : 'حلو كتير، بس انتظرت شوي.',
        },
      });
    }
  }
  const salonStats = await prisma.salonReview.aggregate({
    where: { salonId: salon.id },
    _avg: { rating: true },
    _count: { _all: true },
  });
  await prisma.salon.update({
    where: { id: salon.id },
    data: {
      servicesCount: services.length,
      minPriceSyp: new Prisma.Decimal(60000),
      appointmentsCount: appointments.length,
      rating: Number((salonStats._avg.rating ?? 0).toFixed(2)),
      reviewsCount: salonStats._count._all,
    },
  });

  // ── The rental shop ─────────────────────────────────────────────────────
  const rentalOwner = await owner(ctx, hash, {
    name: 'رنا الخطيب',
    username: 'rana_rentals',
    phone: RENTAL_PHONE,
    kind: BusinessKind.RENTAL,
    business: 'بيت الفساتين',
  });
  const shop = await prisma.rentalShop.create({
    data: {
      ownerId: rentalOwner.id,
      name: 'بيت الفساتين',
      slug: 'bayt-alfasatin',
      tagline: 'فساتين سهرة وعرايس للإيجار',
      about: 'أكتر من ٢٠٠ فستان سهرة وعرس وخطبة، مع تعديل المقاس بالمحل.',
      status: RentalShopStatus.ACTIVE,
      governorate: 'دمشق',
      city: 'دمشق',
      district: 'الشعلان',
      addressLine: 'شارع الحمرا، بناء ٧، الطابق الأول',
      phone: RENTAL_PHONE,
      whatsapp: RENTAL_PHONE,
      logoUrl: photo('boutique,dress', 201),
      coverUrl: photo('gown,dress', 202),
      closedWeekdays: [5],
      leadDays: 1,
      cleaningBufferDays: 1,
      minRentalDays: 1,
      maxRentalDays: 5,
      cancellationHours: 48,
      delivers: true,
      deliveryFee: new Prisma.Decimal(20000),
      offersAlterations: true,
      rentalTerms:
        'التأمين بيرجع كامل إذا رجعت القطعة متل ما طلعت. البقع البسيطة علينا، والتمزق أو الحروق بتنخصم من التأمين. منطلب صورة الهوية وقت الاستلام.',
      isFeatured: true,
      media: {
        create: [203, 204].map((lock, sortOrder) => ({ url: photo('dress,boutique', lock), sortOrder })),
      },
    },
  });
  const wardrobe: [string, RentalCategory, number, number, string[], string][] = [
    ['فستان سهرة كحلي مطرّز', RentalCategory.EVENING_DRESS, 150000, 200000, ['36', '38', '40'], 'evening,gown'],
    ['فستان عرس دانتيل', RentalCategory.WEDDING_DRESS, 900000, 1500000, ['38', '40'], 'wedding,dress'],
    ['فستان خطبة وردي', RentalCategory.ENGAGEMENT_DRESS, 250000, 300000, ['S', 'M', 'L'], 'pink,gown'],
    ['ثوب شامي مطرّز', RentalCategory.TRADITIONAL, 120000, 150000, ['M', 'L'], 'traditional,dress'],
    ['عباية سوداء بتطريز ذهبي', RentalCategory.ABAYA, 80000, 100000, ['Free size'], 'abaya'],
    ['طقم مجوهرات للعروس', RentalCategory.JEWELRY, 200000, 500000, ['واحد'], 'jewelry,necklace'],
  ];
  const items = [];
  for (const [index, [title, category, price, deposit, sizes, topic]] of wardrobe.entries()) {
    items.push(
      await prisma.rentalItem.create({
        data: {
          shopId: shop.id,
          title,
          category,
          price: new Prisma.Decimal(price),
          priceSyp: new Prisma.Decimal(price),
          basePeriodDays: 3,
          extraDayPrice: new Prisma.Decimal(Math.round(price / 5)),
          deposit: new Prisma.Decimal(deposit),
          lateFeePerDay: new Prisma.Decimal(Math.round(price / 4)),
          retailValue: new Prisma.Decimal(price * 6),
          color: category === RentalCategory.ENGAGEMENT_DRESS ? 'وردي' : null,
          includes: category === RentalCategory.WEDDING_DRESS ? 'طرحة وجيبون' : null,
          sizeNotes: category === RentalCategory.EVENING_DRESS ? 'القصّة صغيرة شوي — اختاري مقاس أكبر.' : null,
          sortOrder: index,
          media: {
            create: [0, 1, 2].map((n) => ({ url: photo(topic, 300 + index * 10 + n), sortOrder: n })),
          },
          variants: {
            create: sizes.map((size, sortOrder) => ({
              size,
              quantity: sortOrder === 1 ? 2 : 1,
              bustCm: /^\d+$/.test(size) ? 80 + (Number(size) - 34) * 2 : null,
              waistCm: /^\d+$/.test(size) ? 62 + (Number(size) - 34) * 2 : null,
              sortOrder,
            })),
          },
        },
        include: { variants: true },
      }),
    );
  }
  const rentals: [number, number, number, RentalBookingStatus][] = [
    [0, 3, 5, RentalBookingStatus.REQUESTED],
    [2, 6, 8, RentalBookingStatus.CONFIRMED],
    [3, -2, 1, RentalBookingStatus.PICKED_UP],
    [0, -14, -12, RentalBookingStatus.COMPLETED],
  ];
  for (const [index, [itemIndex, from, to, status]] of rentals.entries()) {
    const customer = customers[index % customers.length];
    if (!customer) break;
    const item = items[itemIndex];
    const variant = item.variants[0];
    const booking = await prisma.rentalBooking.create({
      data: {
        reference: `RT-DEMO${index + 2}`,
        shopId: shop.id,
        customerId: customer.id,
        itemId: item.id,
        variantId: variant.id,
        status,
        startDate: day(from),
        endDate: day(to),
        blockedUntil: day(to + shop.cleaningBufferDays),
        itemTitle: item.title,
        size: variant.size,
        rentalDays: to - from + 1,
        rentalPrice: item.price,
        deposit: item.deposit,
        lateFeePerDay: item.lateFeePerDay,
        confirmedAt: status === RentalBookingStatus.REQUESTED ? null : day(from - 2),
        pickedUpAt:
          status === RentalBookingStatus.PICKED_UP || status === RentalBookingStatus.COMPLETED
            ? day(from)
            : null,
        returnedAt: status === RentalBookingStatus.COMPLETED ? day(to) : null,
        completedAt: status === RentalBookingStatus.COMPLETED ? day(to) : null,
      },
    });
    if (status === RentalBookingStatus.COMPLETED) {
      await prisma.rentalReview.create({
        data: {
          bookingId: booking.id,
          shopId: shop.id,
          itemId: item.id,
          userId: customer.id,
          rating: 5,
          fit: 'small',
          body: 'الفستان أحلى من الصور، والتأمين رجع كامل بنفس اليوم.',
        },
      });
    }
  }
  await prisma.rentalItem.update({ where: { id: items[0].id }, data: { rating: 5, reviewsCount: 1 } });
  await prisma.rentalShop.update({
    where: { id: shop.id },
    data: {
      itemsCount: items.length,
      minPriceSyp: new Prisma.Decimal(80000),
      bookingsCount: rentals.length,
      rating: 5,
      reviewsCount: 1,
    },
  });

  return { salon: salon.slug, rental: shop.slug };
}
