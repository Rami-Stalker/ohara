import {
  BadRequestException,
  ForbiddenException,
  Injectable,
  Logger,
  NotFoundException,
} from '@nestjs/common';
import {
  CommerceContentStatus,
  NotificationCategory,
  NotificationChannel,
  NotificationType,
  StoryStickerKind,
} from '@prisma/client';
import { AuthUser } from '../../common/decorators/current-user.decorator';
import { assertCanManage } from '../../common/authz';
import { serializePublicUser } from '../../common/serializers';
import { PrismaService } from '../../prisma/prisma.service';
import { contentVisibilityWhere } from '../commerce-content/feed/content-feed.service';
import { NotificationsService } from '../notifications/notifications.service';
import {
  QUESTION_ANSWER_MAX,
  ResponseRow,
  StickerDefinition,
  percentages,
  readStickers,
  stickerKindOf,
  viewerSticker,
} from './story-stickers';

export interface StickerResponseInput {
  option_index?: number;
  text?: string;
  remind?: boolean;
}

/**
 * What viewers do with a story's stickers, and what the author sees of it.
 *
 * Every write goes through the content platform's visibility rule, so a
 * close-friends story's poll cannot be voted on by someone who is not on the
 * list, even holding its ids.
 */
@Injectable()
export class StoryStickersService {
  private readonly logger = new Logger(StoryStickersService.name);

  constructor(
    private readonly prisma: PrismaService,
    private readonly notifications: NotificationsService,
  ) {}

  /** Stickers for a batch of stories, as `viewerId` sees them. */
  async forViewer(
    stories: readonly { id: string; authorId: string; payload: unknown }[],
    viewerId?: string,
  ): Promise<Map<string, ReturnType<typeof viewerSticker>[]>> {
    const result = new Map<string, ReturnType<typeof viewerSticker>[]>();
    const withStickers = stories
      .map((story) => ({ story, stickers: readStickers(story.payload) }))
      .filter((entry) => entry.stickers.length > 0);
    if (withStickers.length === 0) return result;

    const rows = await this.prisma.storyStickerResponse.findMany({
      where: { contentId: { in: withStickers.map((entry) => entry.story.id) } },
      select: { contentId: true, stickerId: true, userId: true, optionIndex: true },
    });
    for (const { story, stickers } of withStickers) {
      const responses = rows.filter((row) => row.contentId === story.id);
      const isAuthor = viewerId === story.authorId;
      result.set(
        story.id,
        stickers.map((sticker) =>
          viewerSticker(sticker, responses, viewerId, isAuthor),
        ),
      );
    }
    return result;
  }

  /**
   * Votes on a poll, asks a question, or sets/clears a countdown reminder.
   * Returns the sticker as she now sees it — a poll's tally appears here.
   */
  async respond(
    userId: string,
    storyId: string,
    stickerId: string,
    input: StickerResponseInput,
  ) {
    const story = await this.prisma.commerceContent.findFirst({
      where: {
        AND: [{ id: storyId, contentType: 'story' }, contentVisibilityWhere(userId)],
      },
      select: { id: true, authorId: true, payload: true, expiresAt: true, status: true },
    });
    if (
      !story ||
      story.status !== CommerceContentStatus.PUBLISHED ||
      (story.expiresAt && story.expiresAt < new Date())
    ) {
      throw new NotFoundException('Story not found or expired');
    }
    const sticker = readStickers(story.payload).find((row) => row.id === stickerId);
    if (!sticker) throw new NotFoundException('Sticker not found');
    if (story.authorId === userId) {
      throw new ForbiddenException('The author does not answer her own sticker');
    }

    const key = { contentId_stickerId_userId: { contentId: storyId, stickerId, userId } };
    const kind = stickerKindOf(sticker);

    switch (sticker.kind) {
      case 'poll': {
        const option = input.option_index;
        if (
          option === undefined ||
          !Number.isInteger(option) ||
          option < 0 ||
          option >= sticker.options.length
        ) {
          throw new BadRequestException('Choose one of the poll options');
        }
        // A vote stands, as in every poll she has used: the first answer is
        // kept and a second tap only shows the tally.
        await this.prisma.storyStickerResponse.upsert({
          where: key,
          create: { contentId: storyId, stickerId, userId, kind, optionIndex: option },
          update: {},
        });
        break;
      }
      case 'question': {
        const text = (input.text ?? '').trim();
        if (!text) throw new BadRequestException('Write a question');
        if (text.length > QUESTION_ANSWER_MAX) {
          throw new BadRequestException(
            `A question is at most ${QUESTION_ANSWER_MAX} characters`,
          );
        }
        await this.prisma.storyStickerResponse.upsert({
          where: key,
          create: { contentId: storyId, stickerId, userId, kind, text },
          update: { text },
        });
        break;
      }
      case 'countdown': {
        if (input.remind === false) {
          await this.prisma.storyStickerResponse.deleteMany({
            where: { contentId: storyId, stickerId, userId },
          });
        } else {
          const remindAt = new Date(sticker.endsAt);
          if (remindAt.getTime() <= Date.now()) {
            throw new BadRequestException('This countdown has already ended');
          }
          await this.prisma.storyStickerResponse.upsert({
            where: key,
            create: { contentId: storyId, stickerId, userId, kind, remindAt },
            update: {},
          });
        }
        break;
      }
    }

    const responses = await this.responsesFor(storyId, stickerId);
    return viewerSticker(sticker, responses, userId, false);
  }

  /** The author's view: tallies, who voted what, every question, reminders. */
  async results(user: AuthUser, storyId: string) {
    const story = await this.prisma.commerceContent.findFirst({
      where: { id: storyId, contentType: 'story' },
      select: { id: true, authorId: true, payload: true },
    });
    if (!story) throw new NotFoundException('Story not found');
    assertCanManage(story.authorId, user);

    const stickers = readStickers(story.payload);
    if (stickers.length === 0) return [];
    const rows = await this.prisma.storyStickerResponse.findMany({
      where: { contentId: storyId },
      include: { user: true },
      orderBy: { createdAt: 'desc' },
      take: 2000,
    });

    return stickers.map((sticker) => {
      const mine = rows.filter((row) => row.stickerId === sticker.id);
      return this.authorView(sticker, mine);
    });
  }

  private authorView(
    sticker: StickerDefinition,
    rows: { userId: string; optionIndex: number | null; text: string | null; createdAt: Date; user: Parameters<typeof serializePublicUser>[0] }[],
  ) {
    const base = { id: sticker.id, kind: sticker.kind };
    switch (sticker.kind) {
      case 'poll': {
        const votes = sticker.options.map(
          (_, index) => rows.filter((row) => row.optionIndex === index).length,
        );
        return {
          ...base,
          question: sticker.question,
          options: sticker.options,
          total_votes: rows.length,
          results: percentages(votes),
          voters: rows.map((row) => ({
            user: serializePublicUser(row.user),
            option_index: row.optionIndex,
          })),
        };
      }
      case 'question':
        return {
          ...base,
          prompt: sticker.prompt,
          answers: rows.map((row) => ({
            user: serializePublicUser(row.user),
            text: row.text ?? '',
            created_at: row.createdAt.toISOString(),
          })),
        };
      case 'countdown':
        return {
          ...base,
          title: sticker.title,
          ends_at: sticker.endsAt,
          reminders_count: rows.length,
        };
    }
  }

  /**
   * Tells everyone who asked that a countdown has ended. Claims each row
   * before sending, so overlapping passes ring once. The reminder outlives
   * the story — a launch next week was the point of setting it.
   */
  async sendDueCountdownReminders(now = new Date()): Promise<number> {
    const due = await this.prisma.storyStickerResponse.findMany({
      where: {
        kind: StoryStickerKind.COUNTDOWN,
        notifiedAt: null,
        remindAt: { lte: now },
      },
      include: { content: { select: { authorId: true, payload: true, author: { select: { name: true } } } } },
      take: 500,
    });
    let sent = 0;
    for (const row of due) {
      const claimed = await this.prisma.storyStickerResponse.updateMany({
        where: { id: row.id, notifiedAt: null },
        data: { notifiedAt: now },
      });
      if (claimed.count === 0) continue;
      const sticker = readStickers(row.content.payload).find(
        (candidate) => candidate.id === row.stickerId,
      );
      const title = sticker?.kind === 'countdown' ? sticker.title : '';
      try {
        await this.notifications.dispatch(row.userId, {
          user_ids: [row.userId],
          channels: [NotificationChannel.IN_APP, NotificationChannel.PUSH],
          type: NotificationType.story,
          title: `بلّش ${title} ⏰`,
          body: `${row.content.author.name} — العدّ التنازلي اللي طلبتِ تذكير فيه انتهى.`,
          payload: {
            story_id: row.contentId,
            deepLink: `reem://user/${row.content.authorId}`,
          },
          // She asked for this one; it is not a campaign.
          category: NotificationCategory.TRANSACTIONAL,
        });
        sent += 1;
      } catch (error) {
        this.logger.warn(`Countdown reminder failed: ${(error as Error).message}`);
      }
    }
    return sent;
  }

  private async responsesFor(storyId: string, stickerId: string): Promise<ResponseRow[]> {
    return this.prisma.storyStickerResponse.findMany({
      where: { contentId: storyId, stickerId },
      select: { stickerId: true, userId: true, optionIndex: true },
    });
  }
}
