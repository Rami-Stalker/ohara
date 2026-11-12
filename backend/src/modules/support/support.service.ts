import {
  BadRequestException,
  ForbiddenException,
  Injectable,
  Logger,
  NotFoundException,
  Optional,
} from '@nestjs/common';
import {
  SupportPriority,
  SupportTicketStatus,
  UserRole,
} from '@prisma/client';

import { AuthUser } from '../../common/decorators/current-user.decorator';
import { PrismaService } from '../../prisma/prisma.service';
import { NotificationsService } from '../notifications/notifications.service';

/**
 * The customer's way of reaching a person.
 *
 * The admin console could already list tickets and change their status — but
 * nothing could create one, and no message was ever written, so «تواصلي مع
 * الدعم» led nowhere and the queue an operator watched was permanently empty.
 *
 * Q88 puts support hours at 09:00–23:00 and Q60 makes customer service its own
 * role. Neither is much use without a way in.
 */
@Injectable()
export class SupportService {
  private readonly logger = new Logger(SupportService.name);

  constructor(
    private readonly prisma: PrismaService,
    // Optional so the suites that build this service by hand keep working;
    // Nest always provides it through `SupportModule`.
    @Optional() private readonly notifications?: NotificationsService,
  ) {}

  /**
   * Opens a ticket, with her first message already in it.
   *
   * A subject with no body is a subject line somebody has to chase, so the
   * first message is part of opening rather than a second step she might not
   * take.
   */
  async open(
    user: AuthUser,
    input: { subject: string; body: string; category?: string },
  ) {
    // One open conversation at a time per topic. A customer who taps twice
    // should land back in the thread she started, not split her problem across
    // two queues where each half looks unanswered.
    const existing = await this.prisma.supportTicket.findFirst({
      where: {
        userId: user.id,
        category: input.category ?? 'general',
        status: { in: [SupportTicketStatus.OPEN, SupportTicketStatus.PENDING] },
      },
    });

    if (existing) {
      // A second order's complaint folded into the first keeps its own
      // subject in the message, or support reads it as about the first.
      const subject = input.subject.trim();
      const body =
        subject && subject !== existing.subject
          ? `«${subject}»\n${input.body}`
          : input.body;
      await this.reply(existing.id, user, { body });
      return this.detail(existing.id, user);
    }

    const ticket = await this.prisma.supportTicket.create({
      data: {
        userId: user.id,
        subject: input.subject,
        category: input.category ?? 'general',
        status: SupportTicketStatus.OPEN,
        priority: SupportPriority.NORMAL,
        lastMessageAt: new Date(),
        messages: {
          create: { authorId: user.id, body: input.body },
        },
      },
    });

    await this.notifyStaff(ticket.id, null, {
      title: 'تذكرة دعم جديدة',
      body: `${input.subject.trim() || 'بدون عنوان'} — ${this.preview(input.body, 100)}`,
    });

    return this.detail(ticket.id, user);
  }

  /** Her tickets, newest activity first. */
  async listMine(userId: string) {
    const tickets = await this.prisma.supportTicket.findMany({
      where: { userId },
      orderBy: [{ lastMessageAt: 'desc' }, { createdAt: 'desc' }],
      include: { _count: { select: { messages: true } } },
    });

    return tickets.map((ticket) => this.serializeSummary(ticket));
  }

  async detail(ticketId: string, viewer: AuthUser) {
    const ticket = await this.load(ticketId, viewer);
    const isStaff = this.isStaff(viewer.role);

    const messages = await this.prisma.supportMessage.findMany({
      where: {
        ticketId,
        // An internal note is support talking to support. Filtered out rather
        // than marked hidden: a message she can see the existence of is a
        // message she will ask about.
        ...(isStaff ? {} : { internal: false }),
      },
      orderBy: { createdAt: 'asc' },
    });

    return {
      ...this.serializeSummary({ ...ticket, _count: { messages: messages.length } }),
      messages: messages.map((message) => ({
        id: message.id,
        body: message.body,
        internal: message.internal,
        is_mine: message.authorId === viewer.id,
        // Whether it came from the platform at all — she should be able to
        // tell an answer from her own message at a glance.
        from_support: message.authorId !== ticket.userId,
        created_at: message.createdAt,
      })),
    };
  }

  async reply(
    ticketId: string,
    author: AuthUser,
    input: { body: string; internal?: boolean },
  ) {
    const ticket = await this.load(ticketId, author);

    if (ticket.status === SupportTicketStatus.CLOSED) {
      throw new BadRequestException(
        'This conversation is closed — open a new one',
      );
    }

    const isStaff = this.isStaff(author.role);
    if (input.internal && !isStaff) {
      throw new ForbiddenException('Only support can leave an internal note');
    }

    const message = await this.prisma.supportMessage.create({
      data: {
        ticketId,
        authorId: author.id,
        body: input.body,
        internal: input.internal ?? false,
      },
    });

    await this.prisma.supportTicket.update({
      where: { id: ticketId },
      data: {
        lastMessageAt: message.createdAt,
        // Who spoke last is what the queue is sorted by: a ticket waiting on
        // support is `OPEN`, one waiting on her is `PENDING`. An internal note
        // moves neither — it is not an answer.
        ...(input.internal
          ? {}
          : {
              status: isStaff
                ? SupportTicketStatus.PENDING
                : SupportTicketStatus.OPEN,
            }),
      },
    });

    // Whoever answers first owns the conversation, unless somebody already
    // does. Conditional on it still being unowned, so two agents answering in
    // the same second do not take turns overwriting each other.
    if (isStaff && !input.internal && ticket.userId !== author.id) {
      await this.prisma.supportTicket.updateMany({
        where: { id: ticketId, assignedTo: null },
        data: { assignedTo: author.id },
      });
    }

    // An answer she is not told about is an answer she reads a day late.
    // Only a staff reply to someone else's ticket: an internal note is not an
    // answer, and support writing on its own ticket has nobody to tell.
    if (isStaff && !input.internal && ticket.userId !== author.id) {
      await this.notifyCustomer(ticket.id, ticket.userId, message.body);
    }

    // And the other way: she wrote back, so support is waiting on itself.
    if (!isStaff) {
      await this.notifyStaff(ticket.id, ticket.assignedTo, {
        title: 'ردّ جديد على تذكرة دعم',
        body: `${ticket.subject} — ${this.preview(message.body, 100)}`,
      });
    }

    return {
      id: message.id,
      body: message.body,
      internal: message.internal,
      is_mine: true,
      from_support: isStaff,
      created_at: message.createdAt,
    };
  }

  private preview(body: string, max: number): string {
    const flat = body.replace(/\s+/g, ' ').trim();
    return flat.length > max ? `${flat.slice(0, max - 1)}…` : flat;
  }

  /**
   * Tells support a customer is waiting.
   *
   * The assignee when there is one — a ticket somebody owns should ring only
   * their phone. Otherwise the front line (support agents and support admins),
   * capped so a busy afternoon cannot fan out to the whole company.
   */
  private async notifyStaff(
    ticketId: string,
    assignedTo: string | null,
    notice: { title: string; body: string },
  ) {
    if (!this.notifications) return;
    try {
      // An owner who has since been suspended or deleted cannot answer; a
      // ticket that rings only her phone rings nobody. Fall back to the line.
      const owner = assignedTo
        ? await this.prisma.user.findFirst({
            where: { id: assignedTo, deletedAt: null, disabledAt: null },
            select: { id: true },
          })
        : null;
      const recipients = owner
        ? [owner.id]
        : (
            await this.prisma.user.findMany({
              where: {
                role: { in: [UserRole.SUPPORT, UserRole.SUPPORT_ADMIN] },
                deletedAt: null,
                // A suspended agent cannot sign in to answer; ringing her
                // phone only spends one of the capped slots on nobody.
                disabledAt: null,
              },
              select: { id: true },
              take: 25,
            })
          ).map((user) => user.id);
      for (const userId of recipients) {
        await this.notifications.notifyAccount({
          userId,
          title: notice.title,
          body: notice.body,
          data: {
            support_ticket_id: ticketId,
            kind: 'support_ticket',
            deep_link: 'reem://admin/support',
          },
        });
      }
    } catch (error) {
      this.logger.warn(
        `Support staff notification failed: ${(error as Error).message}`,
      );
    }
  }

  private async notifyCustomer(ticketId: string, userId: string, body: string) {
    if (!this.notifications) return;
    const preview = this.preview(body, 140);
    try {
      await this.notifications.notifyAccount({
        userId,
        title: 'ردّ عليكِ فريق الدعم',
        body: preview,
        data: {
          support_ticket_id: ticketId,
          deep_link: `reem://support/${ticketId}`,
        },
      });
    } catch (error) {
      // The reply is saved either way; a failed notice must not undo it.
      this.logger.warn(
        `Support reply notification failed: ${(error as Error).message}`,
      );
    }
  }

  /** She can close her own conversation; so can support. */
  async close(ticketId: string, user: AuthUser) {
    await this.load(ticketId, user);
    await this.prisma.supportTicket.update({
      where: { id: ticketId },
      data: { status: SupportTicketStatus.CLOSED },
    });
    return { message: 'Ticket closed' };
  }

  // ── Internals ─────────────────────────────────────────────────────────

  /**
   * Loads a ticket the reader is part of.
   *
   * Not a 403 for a stranger: confirming that a ticket id exists tells whoever
   * guessed it that somebody had a problem, which is not theirs to know.
   */
  private async load(ticketId: string, user: AuthUser) {
    const ticket = await this.prisma.supportTicket.findUnique({
      where: { id: ticketId },
    });
    if (!ticket) throw new NotFoundException('Ticket not found');
    if (ticket.userId !== user.id && !this.isStaff(user.role)) {
      throw new NotFoundException('Ticket not found');
    }
    return ticket;
  }

  private isStaff(role: UserRole): boolean {
    return (
      role === UserRole.SUPER_ADMIN ||
      role === UserRole.SUPPORT_ADMIN ||
      role === UserRole.OPERATIONS_ADMIN ||
      role === UserRole.SUPPORT ||
      role === UserRole.ADMIN
    );
  }

  private serializeSummary(ticket: {
    id: string;
    subject: string;
    status: SupportTicketStatus;
    priority: SupportPriority;
    category: string;
    lastMessageAt: Date | null;
    createdAt: Date;
    _count: { messages: number };
  }) {
    return {
      id: ticket.id,
      subject: ticket.subject,
      status: ticket.status,
      priority: ticket.priority,
      category: ticket.category,
      messages_count: ticket._count.messages,
      last_message_at: ticket.lastMessageAt,
      created_at: ticket.createdAt,
    };
  }
}
