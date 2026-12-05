import { randomBytes } from 'node:crypto';
import {
  BadRequestException,
  ForbiddenException,
  Inject,
  Injectable,
  Logger,
  NotFoundException,
  ServiceUnavailableException,
} from '@nestjs/common';
import {
  CouponType,
  LiveStreamStatus,
  NotificationCategory,
  NotificationChannel,
  NotificationType,
  OfferStatus,
  Prisma,
} from '@prisma/client';
import { serializePublicUser } from '../../common/serializers';
import { Money } from '../../common/money';
import { PrismaService } from '../../prisma/prisma.service';
import { NotificationsService } from '../notifications/notifications.service';
import { leaksContact } from '../product-questions/product-qa';
import { LIVE_VIDEO_PROVIDER, LiveVideoProvider } from './video/live-video.provider';

/** A stream carries a shop window, not the whole shop. */
export const MAX_LIVE_PRODUCTS = 20;
/** A stream left running is ended for her after this long. */
export const MAX_LIVE_HOURS = 6;
/** A scheduled stream not started this long after its time is cancelled. */
export const SCHEDULE_GRACE_HOURS = 2;
export const COMMENT_MAX = 200;
/** A live-only discount, in whole percent. */
export const LIVE_DISCOUNT_RANGE = { min: 5, max: 70 } as const;

const STREAM_INCLUDE = {
  seller: true,
  coupon: { select: { code: true, discountPercent: true, isActive: true, expiresAt: true } },
  products: {
    orderBy: [{ pinnedAt: { sort: 'desc', nulls: 'last' } }, { sortOrder: 'asc' }],
    include: {
      offer: {
        select: {
          id: true,
          price: true,
          currency: true,
          status: true,
          stock: true,
          product: {
            select: {
              id: true,
              title: true,
              media: { select: { url: true }, orderBy: { sortOrder: 'asc' }, take: 1 },
            },
          },
        },
      },
    },
  },
  _count: { select: { reminders: true } },
} satisfies Prisma.LiveStreamInclude;

type StreamRecord = Prisma.LiveStreamGetPayload<{ include: typeof STREAM_INCLUDE }>;

/**
 * «بث مباشر» — a boutique shows her pieces live, pins one at a time, and may
 * give viewers a code that only works while she is on air.
 *
 * ## What is new and what is reused
 *
 * The stream, its products, comments and reminders are new. The live-only
 * offer is not: it is an ordinary seller-funded `Coupon`, scoped to her shop
 * and expiring when the stream ends, so checkout applies it exactly as any
 * other code. Video goes through `LiveVideoProvider`; without one, a stream
 * can be scheduled and stocked but not started.
 *
 * ## Comments
 *
 * Stored here rather than sent through the video provider, so they are
 * moderated and kept: phone numbers and links are refused (the same rule as
 * product Q&A), and the boutique may hide any comment on her stream.
 */
@Injectable()
export class LiveService {
  private readonly logger = new Logger(LiveService.name);

  constructor(
    private readonly prisma: PrismaService,
    private readonly notifications: NotificationsService,
    @Inject(LIVE_VIDEO_PROVIDER) private readonly video: LiveVideoProvider,
  ) {}

  get videoEnabled(): boolean {
    return this.video.enabled;
  }

  // ── The boutique ─────────────────────────────────────────────────────────

  async create(
    sellerId: string,
    input: {
      title: string;
      cover_url?: string;
      scheduled_at?: string;
      offer_ids: string[];
      live_discount_percent?: number;
    },
  ) {
    const title = input.title.trim();
    if (title.length < 3 || title.length > 80) {
      throw new BadRequestException('A title is 3–80 characters');
    }
    const offerIds = [...new Set(input.offer_ids)];
    if (offerIds.length === 0 || offerIds.length > MAX_LIVE_PRODUCTS) {
      throw new BadRequestException(`Choose 1–${MAX_LIVE_PRODUCTS} of your listings`);
    }
    const own = await this.prisma.sellerOffer.count({
      where: { id: { in: offerIds }, sellerId, status: OfferStatus.ACTIVE },
    });
    if (own !== offerIds.length) {
      throw new BadRequestException('Only your own live listings can be shown');
    }
    const scheduledAt = input.scheduled_at ? new Date(input.scheduled_at) : null;
    if (scheduledAt && (Number.isNaN(scheduledAt.getTime()) || scheduledAt.getTime() < Date.now() - 60_000)) {
      throw new BadRequestException('Schedule the stream in the future');
    }
    this.assertDiscount(input.live_discount_percent);

    const stream = await this.prisma.liveStream.create({
      data: {
        seller: { connect: { id: sellerId } },
        title,
        coverUrl: input.cover_url ?? null,
        scheduledAt,
        room: `ohara-${randomBytes(8).toString('hex')}`,
        products: {
          create: offerIds.map((offerId, index) => ({ offerId, sortOrder: index })),
        },
        // A dormant coupon: woken when she goes live, killed when she stops.
        ...(input.live_discount_percent
          ? {
              coupon: {
                create: this.couponData(sellerId, title, input.live_discount_percent),
              },
            }
          : {}),
      },
      select: { id: true },
    });
    return this.detail(stream.id, sellerId);
  }

  /** Goes on air: the code wakes up, reminders go out, she gets a publishing token. */
  async start(sellerId: string, streamId: string, now = new Date()) {
    if (!this.video.enabled) {
      throw new ServiceUnavailableException({
        code: 'LIVE_NOT_CONFIGURED',
        message: 'البث المباشر غير مفعّل بعد.',
      });
    }
    const stream = await this.owned(sellerId, streamId);
    if (stream.status !== LiveStreamStatus.SCHEDULED && stream.status !== LiveStreamStatus.LIVE) {
      throw new BadRequestException('This stream has ended');
    }
    if (stream.status === LiveStreamStatus.SCHEDULED) {
      await this.prisma.$transaction([
        this.prisma.liveStream.update({
          where: { id: streamId },
          data: { status: LiveStreamStatus.LIVE, startedAt: now },
        }),
        ...(stream.couponId
          ? [
              this.prisma.coupon.update({
                where: { id: stream.couponId },
                data: {
                  isActive: true,
                  expiresAt: new Date(now.getTime() + MAX_LIVE_HOURS * 3_600_000),
                },
              }),
            ]
          : []),
      ]);
      await this.announce(stream);
    }
    return this.video.join({
      room: stream.room,
      identity: `seller-${sellerId}`,
      displayName: stream.seller.name,
      canPublish: true,
    });
  }

  async end(sellerId: string, streamId: string, now = new Date()) {
    const stream = await this.owned(sellerId, streamId);
    await this.close(stream.id, stream.status === LiveStreamStatus.LIVE ? LiveStreamStatus.ENDED : LiveStreamStatus.CANCELLED, now);
    return this.detail(streamId, sellerId);
  }

  async pin(sellerId: string, streamId: string, offerId: string) {
    const stream = await this.owned(sellerId, streamId);
    const updated = await this.prisma.liveStreamProduct.updateMany({
      where: { streamId: stream.id, offerId },
      data: { pinnedAt: new Date() },
    });
    if (updated.count === 0) throw new NotFoundException('That listing is not in this stream');
    return this.detail(streamId, sellerId);
  }

  async hideComment(sellerId: string, streamId: string, commentId: string) {
    await this.owned(sellerId, streamId);
    const hidden = await this.prisma.liveStreamComment.updateMany({
      where: { id: commentId, streamId, hiddenAt: null },
      data: { hiddenAt: new Date() },
    });
    if (hidden.count === 0) throw new NotFoundException('Comment not found');
    return { id: commentId, hidden: true };
  }

  /** Moderation: hide any comment, on any stream. */
  async moderateComment(commentId: string) {
    const hidden = await this.prisma.liveStreamComment.updateMany({
      where: { id: commentId, hiddenAt: null },
      data: { hiddenAt: new Date() },
    });
    if (hidden.count === 0) throw new NotFoundException('Comment not found');
    return { id: commentId, hidden: true };
  }

  async mine(sellerId: string) {
    const rows = await this.prisma.liveStream.findMany({
      where: { sellerId },
      include: STREAM_INCLUDE,
      orderBy: { createdAt: 'desc' },
      take: 30,
    });
    return rows.map((row) => this.serialize(row, sellerId, false));
  }

  // ── Viewers ──────────────────────────────────────────────────────────────

  /** What is on now, then what is coming. */
  async feed(viewerId?: string) {
    const now = new Date();
    const rows = await this.prisma.liveStream.findMany({
      where: {
        OR: [
          { status: LiveStreamStatus.LIVE },
          { status: LiveStreamStatus.SCHEDULED, scheduledAt: { gt: now } },
        ],
      },
      include: STREAM_INCLUDE,
      orderBy: [{ status: 'asc' }, { scheduledAt: 'asc' }],
      take: 30,
    });
    const reminded = await this.remindedSet(viewerId, rows.map((row) => row.id));
    return rows
      .sort((a, b) => Number(b.status === 'LIVE') - Number(a.status === 'LIVE'))
      .map((row) => this.serialize(row, viewerId, reminded.has(row.id)));
  }

  async detail(streamId: string, viewerId?: string) {
    const row = await this.prisma.liveStream.findUnique({
      where: { id: streamId },
      include: STREAM_INCLUDE,
    });
    if (!row) throw new NotFoundException('Stream not found');
    const reminded = await this.remindedSet(viewerId, [row.id]);
    return this.serialize(row, viewerId, reminded.has(row.id));
  }

  /** A watch-only token. A guest watches under a throwaway identity. */
  async watch(streamId: string, viewer: { id?: string; name?: string }) {
    const stream = await this.prisma.liveStream.findUnique({ where: { id: streamId } });
    if (!stream) throw new NotFoundException('Stream not found');
    if (stream.status !== LiveStreamStatus.LIVE) {
      throw new BadRequestException({ code: 'NOT_LIVE', message: 'البث مو شغّال هلّق.' });
    }
    if (!this.video.enabled) {
      throw new ServiceUnavailableException({ code: 'LIVE_NOT_CONFIGURED', message: 'البث المباشر غير مفعّل بعد.' });
    }
    return this.video.join({
      room: stream.room,
      identity: viewer.id ? `user-${viewer.id}` : `guest-${randomBytes(6).toString('hex')}`,
      displayName: viewer.name ?? 'زائرة',
      canPublish: false,
    });
  }

  async comments(streamId: string, after?: string) {
    const since = after ? new Date(after) : null;
    const rows = await this.prisma.liveStreamComment.findMany({
      where: {
        streamId,
        hiddenAt: null,
        ...(since && !Number.isNaN(since.getTime()) ? { createdAt: { gt: since } } : {}),
      },
      include: { user: true },
      orderBy: { createdAt: 'desc' },
      take: 50,
    });
    return rows.reverse().map((row) => ({
      id: row.id,
      text: row.text,
      user: serializePublicUser(row.user),
      created_at: row.createdAt.toISOString(),
    }));
  }

  async comment(userId: string, streamId: string, text: string) {
    const stream = await this.prisma.liveStream.findUnique({
      where: { id: streamId },
      select: { status: true },
    });
    if (!stream) throw new NotFoundException('Stream not found');
    if (stream.status !== LiveStreamStatus.LIVE) {
      throw new BadRequestException({ code: 'NOT_LIVE', message: 'البث مو شغّال هلّق.' });
    }
    const clean = text.trim().replace(/\s+/g, ' ');
    if (!clean || clean.length > COMMENT_MAX) {
      throw new BadRequestException(`A comment is 1–${COMMENT_MAX} characters`);
    }
    if (leaksContact(clean)) {
      throw new BadRequestException({
        code: 'CONTACT_DETAILS_NOT_ALLOWED',
        message: 'بلا أرقام أو روابط — خلّي البيع داخل أوهارا.',
      });
    }
    const row = await this.prisma.liveStreamComment.create({
      data: { streamId, userId, text: clean },
      include: { user: true },
    });
    return {
      id: row.id,
      text: row.text,
      user: serializePublicUser(row.user),
      created_at: row.createdAt.toISOString(),
    };
  }

  /** «ذكّريني» — toggles. */
  async toggleReminder(userId: string, streamId: string) {
    const stream = await this.prisma.liveStream.findUnique({
      where: { id: streamId },
      select: { status: true },
    });
    if (!stream) throw new NotFoundException('Stream not found');
    if (stream.status !== LiveStreamStatus.SCHEDULED) {
      throw new BadRequestException('Reminders are for streams that have not started');
    }
    const key = { streamId_userId: { streamId, userId } };
    const existing = await this.prisma.liveStreamReminder.findUnique({ where: key });
    if (existing) {
      await this.prisma.liveStreamReminder.delete({ where: key });
      return { reminded: false };
    }
    await this.prisma.liveStreamReminder.create({ data: { streamId, userId } });
    return { reminded: true };
  }

  // ── The sweep ────────────────────────────────────────────────────────────

  /** Ends streams left on air and cancels ones that never started. */
  async sweep(now = new Date()): Promise<{ ended: number; cancelled: number }> {
    const stale = await this.prisma.liveStream.findMany({
      where: {
        OR: [
          { status: LiveStreamStatus.LIVE, startedAt: { lt: new Date(now.getTime() - MAX_LIVE_HOURS * 3_600_000) } },
          { status: LiveStreamStatus.SCHEDULED, scheduledAt: { lt: new Date(now.getTime() - SCHEDULE_GRACE_HOURS * 3_600_000) } },
        ],
      },
      select: { id: true, status: true },
    });
    let ended = 0;
    let cancelled = 0;
    for (const stream of stale) {
      if (stream.status === LiveStreamStatus.LIVE) {
        await this.close(stream.id, LiveStreamStatus.ENDED, now);
        ended += 1;
      } else {
        await this.close(stream.id, LiveStreamStatus.CANCELLED, now);
        cancelled += 1;
      }
    }
    return { ended, cancelled };
  }

  // ── Internals ────────────────────────────────────────────────────────────

  private async close(streamId: string, status: LiveStreamStatus, now: Date) {
    const stream = await this.prisma.liveStream.findUniqueOrThrow({ where: { id: streamId } });
    if (stream.status === LiveStreamStatus.ENDED || stream.status === LiveStreamStatus.CANCELLED) {
      return;
    }
    await this.prisma.$transaction([
      this.prisma.liveStream.update({
        where: { id: streamId },
        data: { status, endedAt: now },
      }),
      // The code dies with the stream: «بس خلال البث».
      ...(stream.couponId
        ? [
            this.prisma.coupon.update({
              where: { id: stream.couponId },
              data: { isActive: false, expiresAt: now },
            }),
          ]
        : []),
    ]);
    if (stream.status === LiveStreamStatus.LIVE) await this.video.closeRoom(stream.room);
  }

  /** Reminder holders first, then followers, each told once. */
  private async announce(stream: StreamRecord) {
    const reminders = await this.prisma.liveStreamReminder.findMany({
      where: { streamId: stream.id, notifiedAt: null },
      select: { userId: true },
      take: 2000,
    });
    const followers = await this.prisma.follow.findMany({
      where: { followingId: stream.sellerId },
      select: { followerId: true },
      take: 2000,
    });
    const audience = [...new Set([...reminders.map((r) => r.userId), ...followers.map((f) => f.followerId)])];
    await this.prisma.liveStreamReminder.updateMany({
      where: { streamId: stream.id, notifiedAt: null },
      data: { notifiedAt: new Date() },
    });
    for (let index = 0; index < audience.length; index += 200) {
      const batch = audience.slice(index, index + 200);
      try {
        await this.notifications.dispatch(stream.sellerId, {
          user_ids: batch,
          channels: [NotificationChannel.IN_APP, NotificationChannel.PUSH],
          type: NotificationType.promo,
          title: `${stream.seller.name} مباشر هلّق 🔴`,
          body: stream.title,
          payload: { live_stream_id: stream.id, deepLink: `reem://live/${stream.id}` },
          category: NotificationCategory.MARKETING,
        });
      } catch (error) {
        this.logger.warn(`Live announcement failed: ${(error as Error).message}`);
      }
    }
  }

  private couponData(sellerId: string, title: string, percent: number) {
    return {
      code: `LIVE${randomBytes(3).toString('hex').toUpperCase()}`,
      title: `عرض البث: ${title}`.slice(0, 120),
      type: CouponType.PERCENTAGE,
      discountPercent: percent,
      perUserLimit: 1,
      sellerId,
      fundedBySeller: true,
      // Dormant until the stream starts.
      isActive: false,
      expiresAt: new Date(),
    };
  }

  private assertDiscount(percent?: number) {
    if (percent === undefined || percent === null) return;
    if (!Number.isInteger(percent) || percent < LIVE_DISCOUNT_RANGE.min || percent > LIVE_DISCOUNT_RANGE.max) {
      throw new BadRequestException(
        `A live discount is ${LIVE_DISCOUNT_RANGE.min}–${LIVE_DISCOUNT_RANGE.max}%`,
      );
    }
  }

  private async owned(sellerId: string, streamId: string) {
    const stream = await this.prisma.liveStream.findUnique({
      where: { id: streamId },
      include: STREAM_INCLUDE,
    });
    if (!stream) throw new NotFoundException('Stream not found');
    if (stream.sellerId !== sellerId) throw new ForbiddenException('Not your stream');
    return stream;
  }

  private async remindedSet(viewerId: string | undefined, ids: string[]) {
    if (!viewerId || ids.length === 0) return new Set<string>();
    const rows = await this.prisma.liveStreamReminder.findMany({
      where: { userId: viewerId, streamId: { in: ids } },
      select: { streamId: true },
    });
    return new Set(rows.map((row) => row.streamId));
  }

  private serialize(row: StreamRecord, viewerId: string | undefined, reminded: boolean) {
    const live = row.status === LiveStreamStatus.LIVE;
    const coupon = row.coupon;
    return {
      id: row.id,
      title: row.title,
      cover_url: row.coverUrl,
      status: row.status.toLowerCase(),
      scheduled_at: row.scheduledAt?.toISOString() ?? null,
      started_at: row.startedAt?.toISOString() ?? null,
      ended_at: row.endedAt?.toISOString() ?? null,
      seller: serializePublicUser(row.seller),
      is_mine: row.sellerId === viewerId,
      reminded,
      reminders_count: row._count.reminders,
      video_available: this.video.enabled,
      // Shown only while it can be used — or to her.
      live_offer:
        coupon && (live || row.sellerId === viewerId)
          ? {
              code: coupon.code,
              discount_percent: Number(coupon.discountPercent),
              active: live && coupon.isActive,
            }
          : null,
      products: row.products
        .filter((item) => item.offer.status === OfferStatus.ACTIVE)
        .map((item) => ({
          offer_id: item.offer.id,
          pinned: item.pinnedAt !== null && item === row.products.find((p) => p.pinnedAt !== null),
          price: Money.of(item.offer.price, item.offer.currency).toJSON(),
          in_stock: item.offer.stock > 0,
          // Compact: the stream screen polls this, and a tap opens the full page.
          product: {
            id: item.offer.product.id,
            title: item.offer.product.title,
            image: item.offer.product.media[0]?.url ?? null,
          },
        })),
    };
  }
}
