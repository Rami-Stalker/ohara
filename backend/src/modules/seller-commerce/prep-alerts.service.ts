import { Injectable, Logger, Optional } from '@nestjs/common';
import { PrismaService } from '../../prisma/prisma.service';
import { NotificationsService } from '../notifications/notifications.service';
import { DUE_SOON_MS, PREPARING_STATUSES, prepareBy, prepStateOf } from './prep-deadline';

/** The longest a parcel can promise; bounds how far back the check reads. */
const MAX_HANDLING_DAYS = 30;

/**
 * «٣ طلبات لازم تجهزيها اليوم» — told before a parcel is late, not after.
 *
 * Her preparation time is a promise every product page makes to the customer,
 * and nothing watched it: a parcel could sit unconfirmed past its date with
 * nobody saying anything until the customer did. Hourly, each seller hears
 * once about each parcel that is due within half a day or already late.
 */
@Injectable()
export class PrepAlertsService {
  private readonly logger = new Logger(PrepAlertsService.name);

  constructor(
    private readonly prisma: PrismaService,
    @Optional() private readonly notifications?: NotificationsService,
  ) {}

  async alertDue(now = new Date()): Promise<number> {
    const parcels = await this.prisma.sellerOrder.findMany({
      where: {
        status: { in: [...PREPARING_STATUSES] },
        prepAlertedAt: null,
        createdAt: {
          gte: new Date(now.getTime() - (MAX_HANDLING_DAYS + 1) * 24 * 60 * 60_000),
        },
      },
      select: {
        id: true,
        number: true,
        sellerId: true,
        status: true,
        createdAt: true,
        confirmedAt: true,
        items: { select: { offer: { select: { handlingDays: true } } } },
      },
      take: 5000,
    });

    const bySeller = new Map<string, Array<{ id: string; number: string; late: boolean }>>();
    for (const parcel of parcels) {
      const deadline = prepareBy(parcel);
      if (deadline.getTime() - now.getTime() > DUE_SOON_MS) continue;
      const state = prepStateOf(parcel, deadline, now);
      if (state === null || state === 'on_time') continue;
      bySeller.set(parcel.sellerId, [
        ...(bySeller.get(parcel.sellerId) ?? []),
        { id: parcel.id, number: parcel.number, late: state === 'late' },
      ]);
    }

    let told = 0;
    for (const [sellerId, due] of bySeller) {
      // Claimed before the notice and only if still unclaimed, so a catch-up
      // run cannot tell her twice about the same parcel.
      const claimed = await this.prisma.sellerOrder.updateMany({
        where: { id: { in: due.map((parcel) => parcel.id) }, prepAlertedAt: null },
        data: { prepAlertedAt: now },
      });
      if (claimed.count === 0) continue;
      const late = due.filter((parcel) => parcel.late).length;
      try {
        await this.notifications?.notifyAccount({
          userId: sellerId,
          title:
            late > 0
              ? late === 1
                ? 'في طلب متأخر عن موعد التجهيز'
                : `${late} طلبات متأخرة عن موعد التجهيز`
              : due.length === 1
                ? 'طلب لازم يتجهّز اليوم'
                : `${due.length} طلبات لازم تتجهّز اليوم`,
          body: `${due.map((parcel) => parcel.number).slice(0, 3).join('، ')} — الزبونة ناطرة.`,
          data: {
            kind: 'prep_due',
            seller_order_ids: due.map((parcel) => parcel.id),
            deep_link: 'reem://seller/orders',
          },
        });
        told += 1;
      } catch (error) {
        this.logger.warn(`Preparation notice failed: ${(error as Error).message}`);
      }
    }
    return told;
  }
}
