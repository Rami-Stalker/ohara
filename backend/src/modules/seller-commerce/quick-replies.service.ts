import {
  BadRequestException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { SellerQuickReply } from '@prisma/client';
import { PrismaService } from '../../prisma/prisma.service';

/** Enough for every question a shop gets daily; past this a list is a search. */
export const QUICK_REPLY_LIMIT = 30;

export interface QuickReplyInput {
  title?: string;
  body?: string;
}

/**
 * «ردود جاهزة» — the answers a shop keeps ready for the questions customers
 * ask all day. They are hers and her team's: every read and write is scoped by
 * the seller id on the token (the shop's, when a team member acts for it), so
 * there is no id here another shop could reach.
 */
@Injectable()
export class QuickRepliesService {
  constructor(private readonly prisma: PrismaService) {}

  /** Most used first, so the answer she gives ten times a day is on top. */
  list(sellerId: string) {
    return this.prisma.sellerQuickReply.findMany({
      where: { sellerId },
      orderBy: [
        { usageCount: 'desc' },
        { lastUsedAt: { sort: 'desc', nulls: 'last' } },
        { createdAt: 'asc' },
      ],
      take: QUICK_REPLY_LIMIT,
    });
  }

  async create(sellerId: string, input: Required<QuickReplyInput>) {
    const data = clean(input);
    return this.prisma.$transaction(async (tx) => {
      // Two phones adding at once must not both slip under the cap.
      await tx.$executeRaw`SELECT pg_advisory_xact_lock(hashtext(${`quick-replies:${sellerId}`}))`;
      const count = await tx.sellerQuickReply.count({ where: { sellerId } });
      if (count >= QUICK_REPLY_LIMIT) {
        throw new BadRequestException({
          code: 'QUICK_REPLY_LIMIT',
          message: `أقصى عدد للردود الجاهزة ${QUICK_REPLY_LIMIT}`,
        });
      }
      return tx.sellerQuickReply.create({
        data: { sellerId, title: data.title!, body: data.body! },
      });
    });
  }

  async update(sellerId: string, id: string, input: QuickReplyInput) {
    const data = clean(input);
    const { count } = await this.prisma.sellerQuickReply.updateMany({
      where: { id, sellerId },
      data,
    });
    if (count === 0) throw new NotFoundException('Quick reply not found');
    return this.prisma.sellerQuickReply.findUniqueOrThrow({ where: { id } });
  }

  async remove(sellerId: string, id: string) {
    const { count } = await this.prisma.sellerQuickReply.deleteMany({
      where: { id, sellerId },
    });
    if (count === 0) throw new NotFoundException('Quick reply not found');
  }

  /** She reached for it; it rises in her list. */
  async markUsed(sellerId: string, id: string) {
    const { count } = await this.prisma.sellerQuickReply.updateMany({
      where: { id, sellerId },
      data: { usageCount: { increment: 1 }, lastUsedAt: new Date() },
    });
    if (count === 0) throw new NotFoundException('Quick reply not found');
  }
}

/** Trimmed, and never blank once trimmed — the DTO cannot see whitespace. */
function clean(input: QuickReplyInput): QuickReplyInput {
  const out: QuickReplyInput = {};
  for (const key of ['title', 'body'] as const) {
    const value = input[key];
    if (value === undefined) continue;
    const trimmed = value.trim();
    if (!trimmed) {
      throw new BadRequestException({
        code: 'QUICK_REPLY_BLANK',
        message: 'العنوان والنص ما لازم يكونوا فاضيين',
      });
    }
    out[key] = trimmed;
  }
  return out;
}

export function serializeQuickReply(reply: SellerQuickReply) {
  return {
    id: reply.id,
    title: reply.title,
    body: reply.body,
    usage_count: reply.usageCount,
    last_used_at: reply.lastUsedAt?.toISOString() ?? null,
  };
}
