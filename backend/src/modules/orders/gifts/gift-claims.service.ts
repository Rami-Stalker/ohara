import {
  BadRequestException,
  ForbiddenException,
  Injectable,
  Logger,
  NotFoundException,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import {
  GiftClaimStatus,
  NotificationCategory,
  NotificationChannel,
  NotificationType,
  OrderStatus,
  Prisma,
} from '@prisma/client';
import { PrismaService } from '../../../prisma/prisma.service';
import { NotificationsService } from '../../notifications/notifications.service';
import {
  GIFT_PENDING_ADDRESS,
  claimDeadline,
  firstName,
  isGiftToken,
  newGiftToken,
  samePhone,
} from './gift-claim';

type Tx = Prisma.TransactionClient;

export interface GiftAddressInput {
  phone: string;
  city: string;
  address_line: string;
  district?: string | null;
  landmark?: string | null;
  latitude?: number | null;
  longitude?: number | null;
}

/**
 * «هدية برابط» — the gift that waits for its address.
 *
 * ## The flow
 *
 * 1. At checkout the buyer names the recipient, her phone and her
 *    governorate (which prices the delivery). The order is placed and paid
 *    like any prepaid order — cash at the door is refused, she is not paying.
 * 2. The buyer sends the link. The recipient opens it — in the app or in any
 *    browser — sees what is coming (never the price) and writes her address.
 *    She proves she is the recipient with the phone number the buyer gave.
 * 3. Until then the boutique may confirm and prepare the parcel, but
 *    `SellerOrderWorkflowService.move` refuses to let it leave the shop.
 * 4. Unclaimed after seven days, the order is cancelled and refunded through
 *    the ordinary cancellation path (`GiftClaimsScheduler`).
 *
 * The buyer never learns the address: the order she sees keeps saying
 * «بانتظار عنوان المستلمة» → «وصل العنوان», which is the point of the feature.
 */
@Injectable()
export class GiftClaimsService {
  private readonly logger = new Logger(GiftClaimsService.name);

  constructor(
    private readonly prisma: PrismaService,
    private readonly notifications: NotificationsService,
    private readonly config: ConfigService,
  ) {}

  /** Written in checkout's transaction, beside the order. */
  async createInCheckout(
    tx: Tx,
    input: { orderId: string; recipientName: string; recipientPhone: string },
    now = new Date(),
  ) {
    return tx.giftClaim.create({
      data: {
        orderId: input.orderId,
        token: newGiftToken(),
        recipientName: input.recipientName.trim(),
        recipientPhone: input.recipientPhone,
        expiresAt: claimDeadline(now),
      },
    });
  }

  /** The link, as the buyer shares it. */
  linkFor(token: string): string {
    const origin = (this.config.get<string>('links.publicOrigin') ?? '').replace(
      /\/+$/,
      '',
    );
    return `${origin}/gift/${token}`;
  }

  /** The buyer's view: whether it has been claimed, and the link to resend. */
  async forBuyer(userId: string, orderId: string) {
    const claim = await this.prisma.giftClaim.findFirst({
      where: { orderId, order: { userId } },
    });
    if (!claim) throw new NotFoundException('This order is not a gift link');
    return this.serializeForBuyer(claim);
  }

  serializeForBuyer(claim: {
    token: string;
    status: GiftClaimStatus;
    recipientName: string;
    expiresAt: Date;
    claimedAt: Date | null;
  }) {
    return {
      status: claim.status.toLowerCase(),
      recipient_name: claim.recipientName,
      url: this.linkFor(claim.token),
      expires_at: claim.expiresAt.toISOString(),
      claimed_at: claim.claimedAt?.toISOString() ?? null,
    };
  }

  /**
   * What the recipient sees before she writes anything: who it is from, the
   * card, what is inside — and never what it cost.
   */
  async preview(token: string) {
    const claim = await this.requireClaim(token);
    const order = await this.prisma.order.findUniqueOrThrow({
      where: { id: claim.orderId },
      select: {
        governorate: true,
        giftFrom: true,
        giftMessage: true,
        giftWrap: true,
        sellerOrders: {
          select: {
            items: {
              select: {
                titleSnapshot: true,
                imageSnapshot: true,
                variantSnapshot: true,
                quantity: true,
              },
            },
          },
        },
      },
    });
    return {
      status: this.effectiveStatus(claim).toLowerCase(),
      recipient_first_name: firstName(claim.recipientName),
      from_name: order.giftFrom,
      message: order.giftMessage,
      wrapped: order.giftWrap,
      governorate: order.governorate,
      expires_at: claim.expiresAt.toISOString(),
      items: order.sellerOrders.flatMap((parcel) =>
        parcel.items.map((item) => ({
          title: item.titleSnapshot,
          image: item.imageSnapshot,
          variant: item.variantSnapshot,
          quantity: item.quantity,
        })),
      ),
    };
  }

  /**
   * The recipient writes her address.
   *
   * The governorate is the buyer's — it is what the delivery was priced on —
   * so only the address within it is hers to write. Refused once claimed or
   * expired, and refused for a phone that is not the one the buyer gave.
   */
  async claim(token: string, input: GiftAddressInput, now = new Date()) {
    const claim = await this.requireClaim(token);
    const status = this.effectiveStatus(claim, now);
    if (status === GiftClaimStatus.CLAIMED) {
      throw new BadRequestException({
        code: 'GIFT_ALREADY_CLAIMED',
        message: 'هالهدية انطلب عنوانها من قبل — بتوصلكِ قريباً.',
      });
    }
    if (status === GiftClaimStatus.EXPIRED) {
      throw new BadRequestException({
        code: 'GIFT_EXPIRED',
        message: 'انتهت مدة الرابط. تواصلي مع اللي بعتتلك الهدية.',
      });
    }
    if (!samePhone(input.phone, claim.recipientPhone)) {
      throw new ForbiddenException({
        code: 'GIFT_PHONE_MISMATCH',
        message: 'هالرقم مو الرقم اللي انبعتت عليه الهدية.',
      });
    }
    const city = input.city.trim();
    const addressLine = input.address_line.trim();
    if (!city || !addressLine) {
      throw new BadRequestException('Write the city and the address');
    }

    const order = await this.prisma.$transaction(async (tx) => {
      const claimed = await tx.giftClaim.updateMany({
        where: { id: claim.id, status: GiftClaimStatus.PENDING },
        data: { status: GiftClaimStatus.CLAIMED, claimedAt: now },
      });
      if (claimed.count === 0) {
        throw new BadRequestException({
          code: 'GIFT_ALREADY_CLAIMED',
          message: 'هالهدية انطلب عنوانها من قبل — بتوصلكِ قريباً.',
        });
      }
      const updated = await tx.order.update({
        where: { id: claim.orderId },
        data: {
          city,
          addressLine,
          district: input.district?.trim() || undefined,
          landmark: input.landmark?.trim() || null,
          latitude: input.latitude ?? null,
          longitude: input.longitude ?? null,
        },
        select: { id: true, number: true, userId: true },
      });
      await tx.orderEvent.create({
        data: {
          orderId: claim.orderId,
          title: 'وصل عنوان المستلمة',
          description: 'الهدية جاهزة للشحن',
          actorRole: 'CUSTOMER',
        },
      });
      return updated;
    });

    if (order.userId) {
      await this.notify(order.userId, order.id, {
        title: 'وصل عنوان الهدية 🎁',
        body: `${firstName(claim.recipientName) ?? 'المستلمة'} عبّت عنوانها، والطلب ${order.number} صار جاهز للشحن.`,
      });
    }
    return { status: 'claimed' };
  }

  /** For `SellerOrderWorkflowService.move`: may this parcel leave the shop? */
  static async assertAddressKnown(tx: Tx, orderId: string): Promise<void> {
    const claim = await tx.giftClaim.findUnique({
      where: { orderId },
      select: { status: true },
    });
    if (claim && claim.status !== GiftClaimStatus.CLAIMED) {
      throw new BadRequestException({
        code: 'GIFT_AWAITING_ADDRESS',
        message: `${GIFT_PENDING_ADDRESS} — جهّزي الطلب، ورح نخبركِ لما يوصل العنوان.`,
      });
    }
  }

  /** Pending claims the sweep should look at. */
  async pendingForSweep() {
    return this.prisma.giftClaim.findMany({
      where: {
        status: GiftClaimStatus.PENDING,
        order: { status: { not: OrderStatus.CANCELLED } },
      },
      include: { order: { select: { id: true, number: true, userId: true } } },
      take: 500,
    });
  }

  async markReminded(id: string, now: Date): Promise<boolean> {
    const claimed = await this.prisma.giftClaim.updateMany({
      where: { id, reminderSentAt: null },
      data: { reminderSentAt: now },
    });
    return claimed.count > 0;
  }

  async markExpired(id: string): Promise<boolean> {
    const claimed = await this.prisma.giftClaim.updateMany({
      where: { id, status: GiftClaimStatus.PENDING },
      data: { status: GiftClaimStatus.EXPIRED },
    });
    return claimed.count > 0;
  }

  async notify(
    userId: string,
    orderId: string,
    message: { title: string; body: string },
  ): Promise<void> {
    try {
      await this.notifications.dispatch(userId, {
        user_ids: [userId],
        channels: [NotificationChannel.IN_APP, NotificationChannel.PUSH],
        type: NotificationType.order,
        title: message.title,
        body: message.body,
        payload: { order_id: orderId },
        category: NotificationCategory.TRANSACTIONAL,
      });
    } catch (error) {
      this.logger.warn(`Gift notice failed: ${(error as Error).message}`);
    }
  }

  private async requireClaim(token: string) {
    if (!isGiftToken(token)) throw new NotFoundException('Gift not found');
    const claim = await this.prisma.giftClaim.findUnique({ where: { token } });
    if (!claim) throw new NotFoundException('Gift not found');
    return claim;
  }

  /** Expired as soon as the deadline passes, even before the sweep runs. */
  private effectiveStatus(
    claim: { status: GiftClaimStatus; expiresAt: Date },
    now = new Date(),
  ): GiftClaimStatus {
    if (
      claim.status === GiftClaimStatus.PENDING &&
      claim.expiresAt.getTime() <= now.getTime()
    ) {
      return GiftClaimStatus.EXPIRED;
    }
    return claim.status;
  }
}
