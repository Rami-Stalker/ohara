import { Injectable } from '@nestjs/common';
import { Prisma, UserRole } from '@prisma/client';
import { AuthUser } from '../../common/decorators/current-user.decorator';
import { resolvePermissions } from '../../common/authorization/permission-resolver';
import { AppPermission } from '../../common/permissions';
import { PrismaService } from '../../prisma/prisma.service';

/** How many of each kind the palette shows; it is a jump, not a list. */
const PER_KIND = 5;

/** Shorter than this reads half the table for a letter or two. */
const MIN_QUERY = 2;

export interface AdminSearchHit {
  /** The console section that opens it — `users`, `orders`, … */
  section: 'users' | 'orders' | 'products' | 'support';
  id: string;
  title: string;
  subtitle: string | null;
  /**
   * What to search for once the section is open: the most specific thing
   * about the hit, so the queue opens on it and not on its namesakes.
   */
  query: string;
}

/**
 * One box for the whole console (Ctrl/⌘ K).
 *
 * An operator with a phone number in front of her used to have to guess
 * which screen it belonged to — the account, an order placed as a guest, a
 * support ticket — and search each in turn. This asks all of them at once.
 *
 * Each kind is searched only if the operator may open its section, decided
 * by the same resolved permissions the guard uses: a support agent finds
 * tickets and orders, never the finance desk's rows, and a hit is never a
 * way into a screen she could not reach by the rail.
 */
@Injectable()
export class AdminSearchService {
  constructor(private readonly prisma: PrismaService) {}

  async search(actor: AuthUser, raw: string) {
    const q = raw.trim();
    if (q.length < MIN_QUERY) return { query: q, hits: [] as AdminSearchHit[] };

    const held =
      actor.role === UserRole.SUPER_ADMIN
        ? null
        : await resolvePermissions(this.prisma, actor.id, actor.role);
    const may = (permission: string) =>
      held === null || held.has(permission) || held.has('*');

    const contains = { contains: q, mode: 'insensitive' as const };
    // Digits only, so «0944 123 456» finds «+963944123456».
    const digits = q.replace(/\D/g, '');
    const phone = digits.length >= 4 ? digits.replace(/^0+/, '') : null;

    const [users, orders, products, tickets] = await Promise.all([
      may(AppPermission.userManage)
        ? this.prisma.user.findMany({
            where: {
              deletedAt: null,
              OR: [
                { name: contains },
                { username: contains },
                { email: contains },
                ...(phone ? [{ phone: { contains: phone } }] : []),
              ],
            },
            select: { id: true, name: true, phone: true, role: true },
            orderBy: { createdAt: 'desc' },
            take: PER_KIND,
          })
        : [],
      may(AppPermission.orderRead)
        ? this.prisma.order.findMany({
            where: {
              OR: [
                { number: contains },
                { recipientName: contains },
                ...(phone ? [{ recipientPhone: { contains: phone } }] : []),
              ],
            },
            select: { id: true, number: true, recipientName: true, status: true },
            orderBy: { createdAt: 'desc' },
            take: PER_KIND,
          })
        : [],
      may(AppPermission.productManage)
        ? this.prisma.product.findMany({
            where: { OR: [{ title: contains }, { slug: contains }, { gtin: contains }] },
            select: { id: true, title: true, slug: true, status: true },
            orderBy: { createdAt: 'desc' },
            take: PER_KIND,
          })
        : [],
      may(AppPermission.supportRead)
        ? this.prisma.supportTicket.findMany({
            where: {
              OR: [
                { subject: contains },
                { user: { name: contains } },
                ...(phone ? [{ user: { phone: { contains: phone } } }] : []),
              ] as Prisma.SupportTicketWhereInput[],
            },
            select: {
              id: true,
              subject: true,
              status: true,
              user: { select: { name: true, phone: true } },
            },
            orderBy: { updatedAt: 'desc' },
            take: PER_KIND,
          })
        : [],
    ]);

    const hits: AdminSearchHit[] = [
      ...users.map((user) => ({
        section: 'users' as const,
        id: user.id,
        title: user.name,
        subtitle: [user.phone, user.role.toLowerCase()].filter(Boolean).join(' · '),
        query: user.phone ?? user.name,
      })),
      ...orders.map((order) => ({
        section: 'orders' as const,
        id: order.id,
        title: order.number,
        subtitle: [order.recipientName, order.status.toLowerCase()]
          .filter(Boolean)
          .join(' · '),
        query: order.number,
      })),
      ...products.map((product) => ({
        section: 'products' as const,
        id: product.id,
        title: product.title,
        subtitle: product.status.toLowerCase(),
        query: product.slug,
      })),
      ...tickets.map((ticket) => ({
        section: 'support' as const,
        id: ticket.id,
        title: ticket.subject,
        subtitle: [ticket.user?.name, ticket.status.toLowerCase()]
          .filter(Boolean)
          .join(' · '),
        // The subject alone matches every «طلبي ما وصل»; her number is hers.
        query: ticket.user?.phone ?? ticket.subject,
      })),
    ];
    return { query: q, hits };
  }
}
