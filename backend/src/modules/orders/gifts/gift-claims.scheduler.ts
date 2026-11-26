import { Injectable, Logger } from '@nestjs/common';
import { ScheduledJob } from '../../../common/scheduling/scheduled-job.decorator';
import { OrdersService } from '../orders.service';
import { sweepAction } from './gift-claim';
import { GiftClaimsService } from './gift-claims.service';

/**
 * «هدية برابط», while nobody is looking: a nudge to the buyer two days before
 * the link expires, and at expiry the order is cancelled and refunded through
 * the ordinary cancellation — the parcel never left the shop, so nothing has
 * to come back.
 */
@Injectable()
export class GiftClaimsScheduler {
  private readonly logger = new Logger(GiftClaimsScheduler.name);

  constructor(
    private readonly gifts: GiftClaimsService,
    private readonly orders: OrdersService,
  ) {}

  @ScheduledJob({ cron: '0 41 * * * *', staleAfterMinutes: 180, catchUp: true })
  async sweep(now = new Date()): Promise<{ reminded: number; expired: number }> {
    let reminded = 0;
    let expired = 0;
    for (const claim of await this.gifts.pendingForSweep()) {
      const action = sweepAction(claim, now);
      const buyerId = claim.order.userId;
      if (action === 'remind' && buyerId) {
        if (!(await this.gifts.markReminded(claim.id, now))) continue;
        reminded += 1;
        await this.gifts.notify(buyerId, claim.orderId, {
          title: 'الهدية لسا بانتظار عنوانها',
          body: `${claim.recipientName} ما عبّت عنوانها لهلّق. ذكّريها وابعتيلها الرابط مرة تانية.`,
        });
      }
      if (action === 'expire') {
        if (!(await this.gifts.markExpired(claim.id))) continue;
        expired += 1;
        if (!buyerId) continue;
        try {
          await this.orders.cancel(
            { kind: 'user', userId: buyerId },
            claim.orderId,
            'انتهت مدة رابط الهدية قبل ما توصل العنوان',
          );
          await this.gifts.notify(buyerId, claim.orderId, {
            title: 'انلغت الهدية',
            body: `${claim.recipientName} ما عبّت العنوان خلال المدة، فانلغى الطلب ${claim.order.number} ورجعنالكِ المبلغ.`,
          });
        } catch (error) {
          this.logger.error(
            `Expired gift ${claim.orderId} could not be cancelled: ${(error as Error).message}`,
          );
        }
      }
    }
    if (reminded + expired > 0) {
      this.logger.log(`Gift links: ${reminded} reminded, ${expired} expired`);
    }
    return { reminded, expired };
  }
}
