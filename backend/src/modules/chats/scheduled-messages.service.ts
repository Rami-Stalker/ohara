import {
  BadRequestException,
  HttpException,
  Injectable,
  Logger,
  NotFoundException,
} from '@nestjs/common';
import { ScheduledMessage } from '@prisma/client';
import { PrismaService } from '../../prisma/prisma.service';
import { ChatsService } from './chats.service';
import { ScheduleMessageDto } from './dto/chat.dto';

/** The earliest a message may be scheduled for, from now. */
const MIN_LEAD_MS = 60 * 1000;

/** The furthest ahead — a year is a reminder, not a conversation. */
const MAX_LEAD_MS = 365 * 24 * 60 * 60 * 1000;

/** Waiting messages one person may hold in one conversation. */
const MAX_PENDING_PER_CHAT = 20;

/** Due messages sent per tick; the rest wait a minute. */
const BATCH = 100;

/** The `client_id` a scheduled message is sent under — see the model. */
export const scheduledClientId = (id: string) => `scheduled:${id}`;

export function serializeScheduledMessage(row: ScheduledMessage) {
  return {
    id: row.id,
    chat_id: row.chatId,
    content: row.content,
    send_at: row.sendAt.toISOString(),
    created_at: row.createdAt.toISOString(),
    client_id: scheduledClientId(row.id),
    status: row.sentAt ? 'sent' : row.failedAt ? 'failed' : 'pending',
    failure_reason: row.failureReason,
  };
}

/**
 * «جدولة الرسالة» — WhatsApp's long press on send.
 *
 * A scheduled message is hers alone until it is due: the other side sees
 * nothing, no preview moves, nothing counts as unread. At `send_at` it goes
 * through `ChatsService.send`, the same door every message uses, so a block
 * placed in the meantime or a conversation closed since is respected rather
 * than bypassed.
 */
@Injectable()
export class ScheduledMessagesService {
  private readonly logger = new Logger(ScheduledMessagesService.name);

  constructor(
    private readonly prisma: PrismaService,
    private readonly chats: ChatsService,
  ) {}

  /** Her waiting messages in this conversation, soonest first. */
  async list(chatId: string, userId: string) {
    await this.chats.assertMember(chatId, userId);
    const rows = await this.prisma.scheduledMessage.findMany({
      where: { chatId, senderId: userId, sentAt: null, failedAt: null },
      orderBy: { sendAt: 'asc' },
    });
    return rows.map(serializeScheduledMessage);
  }

  async schedule(chatId: string, userId: string, dto: ScheduleMessageDto) {
    const chat = await this.chats.assertMember(chatId, userId);
    if (chat.closedAt) {
      throw new BadRequestException('هذه المحادثة مغلقة');
    }
    const content = dto.content.trim();
    if (!content) throw new BadRequestException('اكتبي رسالة');

    const sendAt = new Date(dto.send_at);
    const lead = sendAt.getTime() - Date.now();
    if (Number.isNaN(lead) || lead < MIN_LEAD_MS) {
      throw new BadRequestException('اختاري وقتًا بعد دقيقة على الأقل');
    }
    if (lead > MAX_LEAD_MS) {
      throw new BadRequestException('لا يمكن جدولة رسالة لأكثر من سنة');
    }

    const pending = await this.prisma.scheduledMessage.count({
      where: { chatId, senderId: userId, sentAt: null, failedAt: null },
    });
    if (pending >= MAX_PENDING_PER_CHAT) {
      throw new BadRequestException(
        `لديكِ ${MAX_PENDING_PER_CHAT} رسالة مجدولة في هذه المحادثة بالفعل`,
      );
    }

    const row = await this.prisma.scheduledMessage.create({
      data: { chatId, senderId: userId, content, sendAt },
    });
    return serializeScheduledMessage(row);
  }

  /** Cancelled before it went: the row is simply removed. */
  async cancel(chatId: string, userId: string, scheduledId: string) {
    await this.chats.assertMember(chatId, userId);
    const { count } = await this.prisma.scheduledMessage.deleteMany({
      where: {
        id: scheduledId,
        chatId,
        senderId: userId,
        sentAt: null,
      },
    });
    if (count === 0) throw new NotFoundException('الرسالة المجدولة غير موجودة');
    return { id: scheduledId, cancelled: true };
  }

  /** «أرسليها الآن» — no need to wait for the time she picked. */
  async sendNow(chatId: string, userId: string, scheduledId: string) {
    await this.chats.assertMember(chatId, userId);
    const row = await this.prisma.scheduledMessage.findFirst({
      where: {
        id: scheduledId,
        chatId,
        senderId: userId,
        sentAt: null,
        failedAt: null,
      },
    });
    if (!row) throw new NotFoundException('الرسالة المجدولة غير موجودة');
    return this.dispatch(row, { rethrow: true });
  }

  /**
   * Sends everything due. Called by the scheduler once a minute under its
   * lease, so one instance runs it at a time; and each send is idempotent by
   * `client_id`, so even an overlap would not deliver a message twice.
   */
  async dispatchDue(now = new Date()) {
    const due = await this.prisma.scheduledMessage.findMany({
      where: { sentAt: null, failedAt: null, sendAt: { lte: now } },
      orderBy: { sendAt: 'asc' },
      take: BATCH,
    });
    let sent = 0;
    let failed = 0;
    for (const row of due) {
      const result = await this.dispatch(row, { rethrow: false });
      if (result) sent++;
      else failed++;
    }
    return { sent, failed };
  }

  /**
   * One message, through the ordinary send path. A refusal (blocked, chat
   * closed, she left it) is final and recorded; anything else — the database
   * blinked — leaves the row for the next tick.
   */
  private async dispatch(
    row: ScheduledMessage,
    { rethrow }: { rethrow: boolean },
  ) {
    try {
      const message = await this.chats.send(row.chatId, row.senderId, {
        content: row.content,
        client_id: scheduledClientId(row.id),
      });
      await this.prisma.scheduledMessage.update({
        where: { id: row.id },
        data: { sentAt: new Date(), messageId: message.id },
      });
      return message;
    } catch (error) {
      const refused =
        error instanceof HttpException && error.getStatus() < 500;
      if (refused) {
        await this.prisma.scheduledMessage.update({
          where: { id: row.id },
          data: {
            failedAt: new Date(),
            failureReason: error.message.slice(0, 500),
          },
        });
      } else {
        this.logger.warn(
          `Scheduled message ${row.id} not sent yet: ${String(error)}`,
        );
      }
      if (rethrow) throw error;
      return null;
    }
  }
}
