import {
  BadRequestException,
  ForbiddenException,
  Injectable,
  Logger,
  NotFoundException,
} from '@nestjs/common';
import {
  NotificationCategory,
  NotificationChannel,
  NotificationType,
  OrderStatus,
  Prisma,
  TeamBuyStatus,
} from '@prisma/client';
import { OnEvent } from '@nestjs/event-emitter';
import {
  AppEvent,
  OrderStatusChangedPayload,
} from '../../common/events/app-events';
import { Money } from '../../common/money';
import { PrismaService } from '../../prisma/prisma.service';
import { NotificationsService } from '../notifications/notifications.service';
import {
  DEFAULT_TEAM_WINDOW_HOURS,
  UNLOCK_HOURS,
  isTeamCode,
  joinOutcome,
  newTeamCode,
  validTerms,
} from './team-buy';

type Tx = Prisma.TransactionClient;

const TEAM_INCLUDE = {
  offer: {
    select: {
      id: true,
      price: true,
      currency: true,
      teamPrice: true,
      teamSize: true,
      sellerId: true,
      product: {
        select: {
          id: true,
          title: true,
          media: { orderBy: { sortOrder: 'asc' as const }, take: 1, select: { url: true } },
        },
      },
    },
  },
  members: {
    orderBy: { joinedAt: 'asc' as const },
    include: { user: { select: { id: true, name: true, imageUrl: true } } },
  },
} satisfies Prisma.TeamBuyInclude;

type TeamRecord = Prisma.TeamBuyGetPayload<{ include: typeof TEAM_INCLUDE }>;

/**
 * «اشتري مع صديقاتك» — team prices.
 *
 * ## How it works
 *
 * A boutique sets a team price and size on an offer. A shopper starts a team
 * and shares its link; whoever joins within the window is a member. When the
 * last seat fills, every member may buy that offer at the team price for 48
 * hours — checkout applies it like a flash-sale price (seller-funded, so the
 * commission is computed on what was actually paid) and marks the member's
 * seat used.
 *
 * ## Why nobody pays to join
 *
 * Joining is a promise, not a payment. A team that does not fill expires and
 * nothing has to be refunded; a member who never buys has cost nobody
 * anything. The seller's exposure is bounded by the team size.
 */
@Injectable()
export class TeamBuysService {
  private readonly logger = new Logger(TeamBuysService.name);

  constructor(
    private readonly prisma: PrismaService,
    private readonly notifications: NotificationsService,
  ) {}

  // ── The seller's terms ─────────────────────────────────────────────────

  async setTerms(
    sellerId: string,
    offerId: string,
    terms: { team_price: number | null; team_size?: number | null },
  ) {
    const offer = await this.prisma.sellerOffer.findFirst({
      where: { id: offerId, sellerId },
      select: { id: true, price: true },
    });
    if (!offer) throw new NotFoundException('Offer not found');
    if (terms.team_price === null) {
      await this.prisma.sellerOffer.update({
        where: { id: offerId },
        data: { teamPrice: null, teamSize: null },
      });
      return { offer_id: offerId, team_price: null, team_size: null };
    }
    const size = terms.team_size ?? 2;
    const problem = validTerms(Number(offer.price), {
      teamPrice: terms.team_price,
      teamSize: size,
    });
    if (problem) {
      throw new BadRequestException({ code: 'INVALID_TEAM_TERMS', message: problem });
    }
    await this.prisma.sellerOffer.update({
      where: { id: offerId },
      data: { teamPrice: terms.team_price, teamSize: size },
    });
    return { offer_id: offerId, team_price: terms.team_price, team_size: size };
  }

  // ── Shoppers ────────────────────────────────────────────────────────────

  /** The product page: its team offers and the open teams she could join. */
  async forProduct(productId: string, viewerId?: string) {
    const offers = await this.prisma.sellerOffer.findMany({
      where: {
        productId,
        status: 'ACTIVE',
        isActive: true,
        teamPrice: { not: null },
        teamSize: { not: null },
      },
      select: { id: true, price: true, currency: true, teamPrice: true, teamSize: true },
    });
    if (offers.length === 0) return { offers: [], teams: [], mine: [] };
    const now = new Date();
    const [open, mine] = await Promise.all([
      this.prisma.teamBuy.findMany({
        where: {
          offerId: { in: offers.map((offer) => offer.id) },
          status: TeamBuyStatus.OPEN,
          expiresAt: { gt: now },
        },
        include: TEAM_INCLUDE,
        orderBy: { expiresAt: 'asc' },
        take: 10,
      }),
      viewerId
        ? this.prisma.teamBuy.findMany({
            where: {
              offerId: { in: offers.map((offer) => offer.id) },
              members: { some: { userId: viewerId } },
              OR: [
                { status: TeamBuyStatus.OPEN, expiresAt: { gt: now } },
                { status: TeamBuyStatus.COMPLETE, completedAt: { gt: this.unlockFloor(now) } },
              ],
            },
            include: TEAM_INCLUDE,
          })
        : Promise.resolve([] as TeamRecord[]),
    ]);
    return {
      offers: offers.map((offer) => ({
        offer_id: offer.id,
        price: Money.of(offer.price, offer.currency).toJSON(),
        team_price: Money.of(offer.teamPrice!, offer.currency).toJSON(),
        team_size: offer.teamSize,
      })),
      teams: open.map((team) => this.serialize(team, viewerId)),
      mine: mine.map((team) => this.serialize(team, viewerId)),
    };
  }

  async byCode(code: string, viewerId?: string) {
    return this.serialize(await this.requireByCode(code), viewerId);
  }

  async mine(userId: string) {
    const teams = await this.prisma.teamBuy.findMany({
      where: { members: { some: { userId } } },
      include: TEAM_INCLUDE,
      orderBy: { createdAt: 'desc' },
      take: 30,
    });
    return teams.map((team) => this.serialize(team, userId));
  }

  /** Starts a team; she is its first member. */
  async start(userId: string, offerId: string, now = new Date()) {
    const offer = await this.prisma.sellerOffer.findFirst({
      where: { id: offerId, status: 'ACTIVE', isActive: true },
      select: { id: true, sellerId: true, teamPrice: true, teamSize: true },
    });
    if (!offer?.teamPrice || !offer.teamSize) {
      throw new NotFoundException('This offer has no team price');
    }
    if (offer.sellerId === userId) {
      throw new ForbiddenException('A boutique does not join its own team');
    }
    const existing = await this.activeMembership(userId, offerId, now);
    if (existing) return this.serialize(existing, userId);

    const team = await this.prisma.teamBuy.create({
      data: {
        offerId,
        leaderId: userId,
        code: newTeamCode(),
        size: offer.teamSize,
        expiresAt: new Date(now.getTime() + DEFAULT_TEAM_WINDOW_HOURS * 3_600_000),
        members: { create: { userId } },
      },
      include: TEAM_INCLUDE,
    });
    return this.serialize(team, userId);
  }

  /**
   * Takes a seat. The last seat completes the team and unlocks the price for
   * everyone in it, in one transaction, so two women taking the last seat at
   * once cannot both get it.
   */
  async join(userId: string, code: string, now = new Date()) {
    const found = await this.requireByCode(code);
    if (found.offer.sellerId === userId) {
      throw new ForbiddenException('A boutique does not join its own team');
    }
    const other = await this.activeMembership(userId, found.offerId, now);
    if (other && other.id !== found.id) {
      throw new BadRequestException({
        code: 'ALREADY_IN_A_TEAM',
        message: 'إنتِ بفريق تاني لنفس القطعة.',
      });
    }

    const completed = await this.prisma.$transaction(async (tx) => {
      // Locks the team row so seats are counted one at a time.
      await tx.$queryRaw`SELECT id FROM team_buys WHERE id = ${found.id}::uuid FOR UPDATE`;
      const team = await tx.teamBuy.findUniqueOrThrow({
        where: { id: found.id },
        include: { members: { select: { userId: true } } },
      });
      const outcome = joinOutcome(
        {
          status: team.status,
          expiresAt: team.expiresAt,
          size: team.size,
          members: team.members.length,
          alreadyMember: team.members.some((member) => member.userId === userId),
        },
        now,
      );
      if (outcome === 'already') return false;
      if (outcome === 'expired') {
        throw new BadRequestException({ code: 'TEAM_EXPIRED', message: 'انتهت مدة هالفريق.' });
      }
      if (outcome === 'full') {
        throw new BadRequestException({ code: 'TEAM_FULL', message: 'الفريق اكتمل — ابدئي فريق جديد.' });
      }
      await tx.teamBuyMember.create({ data: { teamId: team.id, userId } });
      if (outcome === 'completes') {
        await tx.teamBuy.update({
          where: { id: team.id },
          data: { status: TeamBuyStatus.COMPLETE, completedAt: now },
        });
        return true;
      }
      return false;
    });

    const team = await this.requireByCode(code);
    if (completed) {
      const price = Money.of(team.offer.teamPrice!, team.offer.currency).toString();
      for (const member of team.members) {
        await this.notify(member.userId, team.code, {
          title: 'اكتمل الفريق 🎉',
          body: `«${team.offer.product.title}» صار إلكِ بـ ${price} لمدة ${UNLOCK_HOURS} ساعة.`,
        });
      }
    } else if (team.leaderId !== userId) {
      const left = team.size - team.members.length;
      await this.notify(team.leaderId, team.code, {
        title: 'انضمّت وحدة لفريقك',
        body: `باقي ${left} لتكتمل «${team.offer.product.title}».`,
      });
    }
    return this.serialize(team, userId);
  }

  // ── Checkout ────────────────────────────────────────────────────────────

  /**
   * The team prices this buyer has unlocked and not yet used, by offer. Read
   * by checkout when it prices each line.
   */
  async unlockedPrices(
    userId: string | null,
    offerIds: readonly string[],
    now = new Date(),
  ): Promise<Map<string, { memberId: string; price: Money }>> {
    const result = new Map<string, { memberId: string; price: Money }>();
    if (!userId || offerIds.length === 0) return result;
    const seats = await this.prisma.teamBuyMember.findMany({
      where: {
        userId,
        usedAt: null,
        team: {
          offerId: { in: [...offerIds] },
          status: TeamBuyStatus.COMPLETE,
          completedAt: { gt: this.unlockFloor(now) },
        },
      },
      include: {
        team: { select: { offerId: true, offer: { select: { teamPrice: true, currency: true } } } },
      },
    });
    for (const seat of seats) {
      if (!seat.team.offer.teamPrice) continue;
      result.set(seat.team.offerId, {
        memberId: seat.id,
        price: Money.of(seat.team.offer.teamPrice, seat.team.offer.currency),
      });
    }
    return result;
  }

  /** Spends the seats an order used, in checkout's transaction. */
  async markUsed(tx: Tx, memberIds: readonly string[], orderId: string, now = new Date()) {
    if (memberIds.length === 0) return;
    const claimed = await tx.teamBuyMember.updateMany({
      where: { id: { in: [...memberIds] }, usedAt: null },
      data: { usedAt: now, orderId },
    });
    if (claimed.count !== memberIds.length) {
      // Two checkouts raced for one seat: the second must not get the price.
      throw new BadRequestException({
        code: 'TEAM_PRICE_USED',
        message: 'سعر الفريق انستخدم بطلب تاني.',
      });
    }
  }

  /**
   * An order that used a seat and was then cancelled gives the seat back, so
   * a payment that timed out does not cost her the team price. Only while the
   * unlock window is still open — after it, there is nothing to give back.
   */
  @OnEvent(AppEvent.OrderStatusChanged)
  async onOrderStatus(payload: OrderStatusChangedPayload): Promise<void> {
    if (payload.status !== OrderStatus.CANCELLED) return;
    try {
      await this.prisma.teamBuyMember.updateMany({
        where: {
          orderId: payload.orderId,
          team: { completedAt: { gt: this.unlockFloor(new Date()) } },
        },
        data: { usedAt: null, orderId: null },
      });
    } catch (error) {
      this.logger.warn(`Team seat not released: ${(error as Error).message}`);
    }
  }

  /** Expires teams that did not fill, and tells their members. */
  async expireStale(now = new Date()): Promise<number> {
    const stale = await this.prisma.teamBuy.findMany({
      where: { status: TeamBuyStatus.OPEN, expiresAt: { lte: now } },
      include: TEAM_INCLUDE,
      take: 500,
    });
    let expired = 0;
    for (const team of stale) {
      const moved = await this.prisma.teamBuy.updateMany({
        where: { id: team.id, status: TeamBuyStatus.OPEN },
        data: { status: TeamBuyStatus.EXPIRED },
      });
      if (moved.count === 0) continue;
      expired += 1;
      for (const member of team.members) {
        await this.notify(member.userId, team.code, {
          title: 'ما اكتمل الفريق',
          body: `«${team.offer.product.title}» — ابدئي فريق جديد وابعتيه لصاحباتك.`,
        });
      }
    }
    return expired;
  }

  // ── Internals ───────────────────────────────────────────────────────────

  private unlockFloor(now: Date): Date {
    return new Date(now.getTime() - UNLOCK_HOURS * 3_600_000);
  }

  /** Her open team, or unused unlocked seat, on this offer. */
  private async activeMembership(userId: string, offerId: string, now: Date) {
    return this.prisma.teamBuy.findFirst({
      where: {
        offerId,
        members: { some: { userId, usedAt: null } },
        OR: [
          { status: TeamBuyStatus.OPEN, expiresAt: { gt: now } },
          { status: TeamBuyStatus.COMPLETE, completedAt: { gt: this.unlockFloor(now) } },
        ],
      },
      include: TEAM_INCLUDE,
    });
  }

  private async requireByCode(code: string): Promise<TeamRecord> {
    if (!isTeamCode(code)) throw new NotFoundException('Team not found');
    const team = await this.prisma.teamBuy.findUnique({
      where: { code },
      include: TEAM_INCLUDE,
    });
    if (!team) throw new NotFoundException('Team not found');
    return team;
  }

  private serialize(team: TeamRecord, viewerId?: string) {
    const now = new Date();
    const status =
      team.status === TeamBuyStatus.OPEN && team.expiresAt <= now
        ? TeamBuyStatus.EXPIRED
        : team.status;
    const mine = team.members.find((member) => member.userId === viewerId);
    const unlockUntil = team.completedAt
      ? new Date(team.completedAt.getTime() + UNLOCK_HOURS * 3_600_000)
      : null;
    return {
      id: team.id,
      code: team.code,
      status: status.toLowerCase(),
      size: team.size,
      seats_taken: team.members.length,
      expires_at: team.expiresAt.toISOString(),
      unlocked_until: unlockUntil?.toISOString() ?? null,
      offer_id: team.offerId,
      product: {
        id: team.offer.product.id,
        title: team.offer.product.title,
        image: team.offer.product.media[0]?.url ?? null,
      },
      price: Money.of(team.offer.price, team.offer.currency).toJSON(),
      team_price: team.offer.teamPrice
        ? Money.of(team.offer.teamPrice, team.offer.currency).toJSON()
        : null,
      // First names only: a team is shared with friends of friends.
      members: team.members.map((member) => ({
        name: member.user.name.trim().split(/\s+/)[0] ?? '',
        image: member.user.imageUrl,
        is_leader: member.userId === team.leaderId,
      })),
      is_member: mine !== undefined,
      used: mine?.usedAt != null,
    };
  }

  private async notify(
    userId: string,
    code: string,
    message: { title: string; body: string },
  ): Promise<void> {
    try {
      await this.notifications.dispatch(userId, {
        user_ids: [userId],
        channels: [NotificationChannel.IN_APP, NotificationChannel.PUSH],
        type: NotificationType.promo,
        title: message.title,
        body: message.body,
        payload: { team_code: code, deepLink: `reem://teams/${code}` },
        category: NotificationCategory.TRANSACTIONAL,
      });
    } catch (error) {
      this.logger.warn(`Team notice failed: ${(error as Error).message}`);
    }
  }
}
