import {
  BadRequestException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { Prisma } from '@prisma/client';
import { PrismaService } from '../../prisma/prisma.service';
import { serializePublicUser } from '../../common/serializers';

/** The longest a list may grow — Instagram's ceiling is far higher, and a
 *  list of a thousand is not "close" any more. */
export const MAX_CLOSE_FRIENDS = 500;

/**
 * «المقرّبات» — the private list a story or post can be published to.
 *
 * ## Privacy
 *
 * Only the owner ever reads her list. Nobody is told they were added or
 * removed. The one thing a friend learns is what any viewer learns: that a
 * story she can see was shared with close friends (the green ring), which is
 * the whole point of the feature.
 *
 * ## Who can be added
 *
 * Anyone with an account, not only followers. The list is an audience, not a
 * relationship; requiring a follow would push her to follow a cousin's shop
 * just to share a story with the cousin.
 */
@Injectable()
export class CloseFriendsService {
  constructor(private readonly prisma: PrismaService) {}

  async list(ownerId: string) {
    const rows = await this.prisma.closeFriend.findMany({
      where: { ownerId, friend: { deletedAt: null } },
      include: { friend: true },
      orderBy: { createdAt: 'desc' },
      take: MAX_CLOSE_FRIENDS,
    });
    return rows.map((row) => ({
      user: serializePublicUser(row.friend),
      added_at: row.createdAt.toISOString(),
    }));
  }

  /**
   * People she is likely to want: those she follows and who follow her back
   * first, then the rest she follows. Optionally narrowed by a search on
   * name or username. Those already on the list are marked, not hidden, so a
   * search for someone she already added still finds her.
   */
  async suggestions(ownerId: string, query?: string) {
    const q = query?.trim();
    const search: Prisma.UserWhereInput = q
      ? {
          OR: [
            { name: { contains: q, mode: 'insensitive' } },
            { username: { contains: q, mode: 'insensitive' } },
          ],
        }
      : {};

    const [following, followers, members] = await Promise.all([
      this.prisma.follow.findMany({
        where: { followerId: ownerId, following: { deletedAt: null, ...search } },
        include: { following: true },
        orderBy: { createdAt: 'desc' },
        take: 200,
      }),
      this.prisma.follow.findMany({
        where: { followingId: ownerId },
        select: { followerId: true },
        take: 2000,
      }),
      this.prisma.closeFriend.findMany({
        where: { ownerId },
        select: { friendId: true },
      }),
    ]);
    const followsBack = new Set(followers.map((row) => row.followerId));
    const added = new Set(members.map((row) => row.friendId));

    let people = following.map((row) => row.following);
    if (q && people.length < 20) {
      // A search reaches beyond the people she follows.
      const others = await this.prisma.user.findMany({
        where: {
          ...search,
          deletedAt: null,
          id: { notIn: [ownerId, ...people.map((user) => user.id)] },
        },
        take: 20 - people.length,
      });
      people = people.concat(others);
    }

    return people
      .filter((user) => user.id !== ownerId)
      .sort(
        (a, b) =>
          Number(followsBack.has(b.id)) - Number(followsBack.has(a.id)),
      )
      .slice(0, 50)
      .map((user) => ({
        user: serializePublicUser(user),
        mutual: followsBack.has(user.id),
        is_close_friend: added.has(user.id),
      }));
  }

  async add(ownerId: string, friendId: string) {
    if (ownerId === friendId) {
      throw new BadRequestException('You are always in your own circle');
    }
    const friend = await this.prisma.user.findFirst({
      where: { id: friendId, deletedAt: null },
      select: { id: true },
    });
    if (!friend) throw new NotFoundException('User not found');
    const count = await this.prisma.closeFriend.count({ where: { ownerId } });
    if (count >= MAX_CLOSE_FRIENDS) {
      throw new BadRequestException({
        code: 'CLOSE_FRIENDS_FULL',
        message: `قائمة المقرّبات بتتسع لـ ${MAX_CLOSE_FRIENDS} شخص.`,
      });
    }
    await this.prisma.closeFriend.upsert({
      where: { ownerId_friendId: { ownerId, friendId } },
      create: { ownerId, friendId },
      update: {},
    });
    return { user_id: friendId, is_close_friend: true };
  }

  async remove(ownerId: string, friendId: string) {
    await this.prisma.closeFriend.deleteMany({ where: { ownerId, friendId } });
    return { user_id: friendId, is_close_friend: false };
  }
}
