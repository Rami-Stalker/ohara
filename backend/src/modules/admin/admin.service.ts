import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import {
  AuditSeverity,
  CommissionStatus,
  Currency,
  LedgerDirection,
  FinancialLedgerType,
  ModerationStatus,
  OrderStatus,
  Prisma,
  ProductStatus,
  ReportStatus,
  SellerOrderStatus,
  SellerVerificationStatus,
  SupportTicketStatus,
  UserRole,
} from '@prisma/client';
import { PrismaService } from '../../prisma/prisma.service';
import { assertCommissionLedgerChange } from '../finance/payout-headroom';
import { Money, REVENUE_STATUSES } from '../../common/money';
import {
  serializeOrder,
  serializeProduct,
  serializeUser,
} from '../../common/serializers';
import { AuthService } from '../auth/auth.service';
import { AuditService } from '../auth/audit.service';
import { PRIVILEGED_ROLES, TotpService } from '../auth/totp/totp.service';
import { ReviewSellerVerificationDto } from '../auth/dto/account.dto';
import {
  AdminAuditQueryDto,
  AdminListQueryDto,
  CreateCommissionRuleDto,
  UpdateCommissionLedgerDto,
  UpdateModerationCaseDto,
  UpdateProductAdminDto,
  UpdateReportDto,
  UpdateSupportTicketDto,
  UpdateUserAdminDto,
  UpsertSystemSettingDto,
} from './dto/admin.dto';
import {
  PRODUCT_CARD_INCLUDE,
  PURCHASABLE_PRODUCT_WHERE,
} from '../../common/catalog/product-include';
import { dayLabel, daysIn } from '../analytics/platform-day';

/** Revenue lives on the sub-order — see CommissionsService for why. */
const revenueStatuses = [...REVENUE_STATUSES];

/** Totals are only ever summed WITHIN a currency. */
function totalsByCurrency(
  rows: { currency: Currency; _sum: { itemsSubtotal: Prisma.Decimal | null } }[],
) {
  return rows.map((row) =>
    Money.of(row._sum.itemsSubtotal ?? 0, row.currency).toJSON(),
  );
}

/**
 * The envelope every admin list speaks.
 *
 * These endpoints used to return a bare array cut at `take`, with no total and
 * no way to ask for the second page — so a console listing "users" was really
 * listing "the twenty-five newest users", and said nothing about the other
 * eleven thousand. Search made it worse, not better: the client filtered the
 * page it happened to be holding, so searching for a woman who signed up last
 * year returned nothing and looked like an answer.
 */
export interface AdminPage<T> {
  items: T[];
  page: number;
  limit: number;
  total: number;
  has_more: boolean;
}

/**
 * The queue filter, only if the table understands it.
 *
 * `status` arrives as a free string because six different enums share one
 * query DTO. Handing an unrecognised token straight to Prisma turns a typo in
 * a URL into a 500; dropping it answers the unfiltered question instead, which
 * is what an operator who mistyped a filter would rather see than a crash.
 */
function statusIn<T extends Record<string, string>>(
  values: T,
  token: string | undefined,
): T[keyof T] | undefined {
  if (!token) return undefined;
  return Object.values(values).includes(token)
    ? (token as T[keyof T])
    : undefined;
}

function pageOf<T>(
  items: T[],
  total: number,
  query: AdminListQueryDto,
): AdminPage<T> {
  return {
    items,
    page: query.page,
    limit: query.limit,
    total,
    has_more: query.page * query.limit < total,
  };
}

/**
 * How far up the staff ladder each role sits.
 *
 * `user:manage` is held by five roles, and until this existed it let every
 * one of them do anything to any account: a support lead could promote a
 * friend to `SUPER_ADMIN`, or suspend the super administrator who hired her.
 * The permission says she may manage accounts; this says *which* — those
 * strictly below her, into roles strictly below her. `SUPER_ADMIN` sits
 * above the ladder and is the only role that may grant or touch its own rank.
 */
export const ROLE_RANK: Readonly<Record<UserRole, number>> = Object.freeze({
  [UserRole.SUPER_ADMIN]: 100,
  [UserRole.ADMIN]: 80,
  [UserRole.OPERATIONS_ADMIN]: 70,
  [UserRole.SUPPORT_ADMIN]: 50,
  [UserRole.FINANCE_ADMIN]: 50,
  [UserRole.CONTENT_MODERATOR]: 50,
  [UserRole.SUPPORT]: 40,
  [UserRole.SELLER]: 0,
  [UserRole.CUSTOMER]: 0,
});

/**
 * Whether [actor] may change an account that holds [target], into [next].
 * Exported so the rule can be pinned by a test without a database.
 */
export function mayAdminister(
  actor: UserRole,
  target: UserRole,
  next?: UserRole,
): boolean {
  if (actor === UserRole.SUPER_ADMIN) return true;
  const rank = ROLE_RANK[actor] ?? 0;
  if ((ROLE_RANK[target] ?? 0) >= rank) return false;
  if (next !== undefined && (ROLE_RANK[next] ?? 0) >= rank) return false;
  return true;
}

/** Who may take over, or release, a ticket somebody else owns. */
const SUPPORT_LEAD_ROLES: UserRole[] = [
  UserRole.SUPER_ADMIN,
  UserRole.ADMIN,
  UserRole.SUPPORT_ADMIN,
];

/** A ceiling on one export; the filters narrow a larger trail. */
const AUDIT_EXPORT_LIMIT = 10_000;

/**
 * One spreadsheet cell. A cell that opens with `=`, `+`, `-` or `@` is a
 * formula to Excel, and metadata carries text people typed — so those are
 * prefixed with an apostrophe rather than executed on an auditor's machine.
 */
function csvCell(value: string): string {
  const safe = /^[=+\-@\t\r]/.test(value) ? `'${value}` : value;
  return /[",\r\n]/.test(safe) ? `"${safe.replace(/"/g, '""')}"` : safe;
}

/** How many of a ticket's latest messages the support queue shows. */
const SUPPORT_CONVERSATION_TAIL = 10;

@Injectable()
export class AdminService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly auth: AuthService,
    private readonly totp: TotpService,
    private readonly audit: AuditService,
  ) {}

  /**
   * Every write on this service is a staff action taken on someone else's
   * account, catalogue, money, or complaint. The console already has a screen
   * that promises an audit trail; until now that trail recorded sign-ins and
   * seller reviews and nothing an administrator did from the other eleven
   * screens. `AuditService.record` swallows its own failures by design, so
   * this never turns a successful moderation action into a 500.
   */
  private trace(
    actorId: string,
    action: string,
    metadata: Prisma.InputJsonValue,
    severity: AuditSeverity = AuditSeverity.INFO,
  ) {
    return this.audit.record({
      actorId,
      action,
      category: 'admin',
      outcome: 'success',
      severity,
      metadata,
    });
  }

  async stats() {
    const now = new Date();
    const currentStart = new Date(now.getTime() - 30 * 24 * 60 * 60_000);
    const previousStart = new Date(now.getTime() - 60 * 24 * 60 * 60_000);
    const currentWindow: Prisma.DateTimeFilter = {
      gte: currentStart,
      lte: now,
    };
    const previousWindow: Prisma.DateTimeFilter = {
      gte: previousStart,
      lt: currentStart,
    };

    const [
      orderAgg,
      currentOrderAgg,
      previousOrderAgg,
      customerCount,
      currentCustomerCount,
      previousCustomerCount,
      sellerCount,
      pendingSellers,
      deliveredCount,
      totalOrders,
      currentDeliveredCount,
      currentTotalOrders,
      previousDeliveredCount,
      previousTotalOrders,
      openSupport,
      moderationOpen,
    ] = await Promise.all([
      this.prisma.sellerOrder.groupBy({
        by: ['currency'],
        where: { status: { in: revenueStatuses } },
        _sum: { itemsSubtotal: true },
      }),
      this.prisma.sellerOrder.groupBy({
        by: ['currency'],
        where: { status: { in: revenueStatuses }, createdAt: currentWindow },
        _sum: { itemsSubtotal: true },
      }),
      this.prisma.sellerOrder.groupBy({
        by: ['currency'],
        where: { status: { in: revenueStatuses }, createdAt: previousWindow },
        _sum: { itemsSubtotal: true },
      }),
      this.prisma.user.count({ where: { role: UserRole.CUSTOMER } }),
      this.prisma.user.count({
        where: { role: UserRole.CUSTOMER, createdAt: currentWindow },
      }),
      this.prisma.user.count({
        where: { role: UserRole.CUSTOMER, createdAt: previousWindow },
      }),
      this.prisma.user.count({ where: { role: UserRole.SELLER } }),
      this.prisma.sellerVerification.count({ where: { status: 'PENDING' } }),
      this.prisma.order.count({ where: { status: OrderStatus.DELIVERED } }),
      this.prisma.order.count(),
      this.prisma.order.count({
        where: { status: OrderStatus.DELIVERED, createdAt: currentWindow },
      }),
      this.prisma.order.count({ where: { createdAt: currentWindow } }),
      this.prisma.order.count({
        where: { status: OrderStatus.DELIVERED, createdAt: previousWindow },
      }),
      this.prisma.order.count({ where: { createdAt: previousWindow } }),
      this.prisma.supportTicket.count({ where: { status: { in: ['OPEN', 'PENDING'] } } }),
      this.prisma.moderationCase.count({ where: { status: 'OPEN' } }),
    ]);

    const totalSales = totalsByCurrency(orderAgg);
    // Trends compare like with like: the primary currency only.
    const primary = (
      rows: { currency: Currency; _sum: { itemsSubtotal: Prisma.Decimal | null } }[],
    ) =>
      // SYP or nothing. Falling back to whatever currency came first compared
      // a month of dollars against a month of pounds and called it a trend.
      Money.of(
        rows.find((row) => row.currency === Currency.SYP)?._sum.itemsSubtotal ??
          0,
        Currency.SYP,
      ).toUnsafeNumber();
    const conversionRate =
      totalOrders > 0 ? (deliveredCount / totalOrders) * 100 : 0;
    const currentConversionRate =
      currentTotalOrders > 0
        ? (currentDeliveredCount / currentTotalOrders) * 100
        : 0;
    const previousConversionRate =
      previousTotalOrders > 0
        ? (previousDeliveredCount / previousTotalOrders) * 100
        : 0;

    return {
      total_sales: totalSales,
      total_orders: totalOrders,
      active_users: customerCount,
      sellers: sellerCount,
      pending_seller_reviews: pendingSellers,
      open_support_tickets: openSupport,
      open_moderation_cases: moderationOpen,
      conversion_rate: Math.round(conversionRate * 10) / 10,
      sales_trend: this.formatTrend(
        primary(currentOrderAgg),
        primary(previousOrderAgg),
      ),
      orders_trend: this.formatTrend(currentTotalOrders, previousTotalOrders),
      users_trend: this.formatTrend(
        currentCustomerCount,
        previousCustomerCount,
      ),
      conversion_trend: this.formatPointTrend(
        currentConversionRate,
        previousConversionRate,
      ),
    };
  }

  async orders(query: AdminListQueryDto = new AdminListQueryDto()) {
    // The old implementation accepted a query object and ignored it entirely,
    // so admins could not filter the order list at all.
    const where: Prisma.OrderWhereInput = query.q
      ? {
          OR: [
            { number: { contains: query.q, mode: 'insensitive' } },
            { recipientName: { contains: query.q, mode: 'insensitive' } },
            { recipientPhone: { contains: query.q } },
          ],
        }
      : {};

    const [orders, total] = await Promise.all([
      this.prisma.order.findMany({
        where,
        orderBy: { createdAt: 'desc' },
        skip: this.skip(query),
        take: query.limit,
        include: {
          sellerOrders: { include: { items: true } },
          user: true,
          payment: true,
        },
      }),
      this.prisma.order.count({ where }),
    ]);

    return pageOf(
      orders.map((order) => ({
        ...serializeOrder(order),
        customer: order.user?.name ?? order.recipientName,
        is_guest: order.userId === null,
        payment_status: order.payment?.status.toLowerCase() ?? 'pending',
        sellers_count: order.sellerOrders.length,
      })),
      total,
      query,
    );
  }

  async products(query: AdminListQueryDto = new AdminListQueryDto()) {
    // `q` was accepted and thrown away here, so the catalogue screen searched
    // whatever twenty-five rows it already had.
    const where: Prisma.ProductWhereInput = {
      ...(statusIn(ProductStatus, query.status) && {
        status: statusIn(ProductStatus, query.status),
      }),
      ...(query.q && {
        OR: [
          { title: { contains: query.q, mode: 'insensitive' } },
          { slug: { contains: query.q, mode: 'insensitive' } },
          { gtin: { contains: query.q, mode: 'insensitive' } },
        ],
      }),
    };

    const [products, total] = await Promise.all([
      this.prisma.product.findMany({
        where,
        orderBy: { createdAt: 'desc' },
        skip: this.skip(query),
        take: query.limit,
        include: PRODUCT_CARD_INCLUDE,
      }),
      this.prisma.product.count({ where }),
    ]);
    return pageOf(
      products.map((product) => serializeProduct(product)),
      total,
      query,
    );
  }

  async users(query: AdminListQueryDto = new AdminListQueryDto()) {
    const where: Prisma.UserWhereInput = query.q
      ? {
          OR: [
            { name: { contains: query.q, mode: 'insensitive' } },
            { username: { contains: query.q, mode: 'insensitive' } },
            { phone: { contains: query.q } },
            { email: { contains: query.q, mode: 'insensitive' } },
          ],
        }
      : {};

    const [users, total] = await Promise.all([
      this.prisma.user.findMany({
        where,
        orderBy: { createdAt: 'desc' },
        skip: this.skip(query),
        take: query.limit,
      }),
      this.prisma.user.count({ where }),
    ]);
    return pageOf(users.map((user) => this.serializeAdminUser(user)), total, query);
  }

  async sellers(query: AdminListQueryDto = new AdminListQueryDto()) {
    const where: Prisma.UserWhereInput = {
      role: UserRole.SELLER,
      ...(query.q && {
        OR: [
          { name: { contains: query.q, mode: 'insensitive' } },
          { username: { contains: query.q, mode: 'insensitive' } },
          { phone: { contains: query.q } },
          { email: { contains: query.q, mode: 'insensitive' } },
        ],
      }),
    };

    const [sellers, total] = await Promise.all([
      this.prisma.user.findMany({
        where,
        orderBy: { createdAt: 'desc' },
        skip: this.skip(query),
        take: query.limit,
        include: { sellerVerification: true },
      }),
      this.prisma.user.count({ where }),
    ]);
    return pageOf(
      sellers.map((seller) => ({
        ...this.serializeAdminUser(seller),
        verification_id: seller.sellerVerification?.id ?? null,
        verification_status:
          seller.sellerVerification?.status.toLowerCase() ?? 'not_submitted',
      })),
      total,
      query,
    );
  }

  async sellerApplications(query: AdminListQueryDto = new AdminListQueryDto()) {
    const where: Prisma.SellerVerificationWhereInput = {
      ...(statusIn(SellerVerificationStatus, query.status) && {
        status: statusIn(SellerVerificationStatus, query.status),
      }),
      ...(query.q && {
        OR: [
          { businessName: { contains: query.q, mode: 'insensitive' } },
          { legalName: { contains: query.q, mode: 'insensitive' } },
          {
            commercialRegistration: {
              contains: query.q,
              mode: 'insensitive',
            },
          },
          { contactEmail: { contains: query.q, mode: 'insensitive' } },
        ],
      }),
    };

    const [applications, total, pending] = await Promise.all([
      this.prisma.sellerVerification.findMany({
        where,
        // Pending work first: a queue sorted purely by recency buries the
        // application that has been waiting longest under today's arrivals.
        orderBy: [{ status: 'asc' }, { submittedAt: 'desc' }],
        skip: this.skip(query),
        take: query.limit,
        include: { user: true },
      }),
      this.prisma.sellerVerification.count({ where }),
      this.prisma.sellerVerification.count({ where: { status: 'PENDING' } }),
    ]);
    return {
      ...pageOf(
        applications.map((application) =>
          this.serializeSellerApplication(application),
        ),
        total,
        query,
      ),
      pending,
    };
  }

  async sellerApplication(id: string) {
    const application = await this.prisma.sellerVerification.findUnique({
      where: { id },
      include: {
        user: true,
        history: { orderBy: { createdAt: 'desc' }, include: { admin: true } },
      },
    });
    if (!application) throw new NotFoundException('Seller application not found');
    return this.serializeSellerApplication(application);
  }

  reviewSellerApplication(
    reviewerId: string,
    id: string,
    dto: ReviewSellerVerificationDto,
  ) {
    return this.auth.reviewSellerVerification(reviewerId, id, dto);
  }

  async updateUser(actorId: string, id: string, dto: UpdateUserAdminDto) {
    const before = await this.checkUserChange(actorId, id, dto);
    return this.applyUserChange(actorId, id, dto, before);
  }

  /**
   * Everything that can refuse an account change, without making it.
   *
   * Separate from the write so a change that needs a second person can be
   * refused when it is *asked for* — a request that could never be carried
   * out should not sit in the approvals queue waiting to fail.
   */
  async checkUserChange(actorId: string, id: string, dto: UpdateUserAdminDto) {
    // Suspending yourself locks the console with nobody inside it, and
    // demoting yourself is the same door closing more slowly.
    if (actorId === id) {
      throw new BadRequestException({
        code: 'CANNOT_ADMINISTER_SELF',
        message: 'Ask another administrator to change your own account',
      });
    }
    if (dto.role === undefined && dto.disabled === undefined) {
      throw new BadRequestException({
        code: 'NOTHING_TO_CHANGE',
        message: 'Send a role, a suspension, or both',
      });
    }
    if (dto.disabled_for_days !== undefined && dto.disabled !== true) {
      throw new BadRequestException({
        code: 'DURATION_WITHOUT_SUSPENSION',
        message: 'A duration only applies to a suspension',
      });
    }
    // A privileged account is only as strong as its weakest sign-in path, and
    // every other factor in this system arrives over a network that Syria can
    // lose for a day. Granting the role before the authenticator exists would
    // create exactly the account that cannot get in during the incident it is
    // needed for — so the order is enforced here rather than left to process.
    if (dto.role && PRIVILEGED_ROLES.includes(dto.role)) {
      if (!(await this.totp.isConfirmed(id))) {
        throw new BadRequestException({
          code: 'TOTP_REQUIRED_FOR_ROLE',
          message:
            'This account must set up an authenticator app before it can hold a privileged role',
        });
      }
    }

    const [actor, before] = await Promise.all([
      this.prisma.user.findUnique({
        where: { id: actorId },
        select: { role: true, disabledAt: true },
      }),
      this.prisma.user.findUnique({
        where: { id },
        select: {
          role: true,
          disabledAt: true,
          deletedAt: true,
          name: true,
          phone: true,
        },
      }),
    ]);
    if (!before) throw new NotFoundException('User not found');
    // Read from the database rather than the token: a role that was taken
    // away a minute ago must not still be wielded by an unexpired session.
    if (!actor || actor.disabledAt) {
      throw new ForbiddenException('Your account cannot administer others');
    }
    if (!mayAdminister(actor.role, before.role, dto.role)) {
      throw new ForbiddenException({
        code: 'ROLE_OUTRANKS_ACTOR',
        message:
          'You can only manage accounts, and grant roles, below your own',
      });
    }
    // She deleted it. Re-enabling would hand an emptied shell a working
    // account, and granting it a role would do the same with staff powers.
    if (before.deletedAt) {
      throw new ConflictException({
        code: 'ACCOUNT_DELETED',
        message: 'This account was deleted by its owner and cannot be changed',
      });
    }
    return {
      role: before.role,
      disabledAt: before.disabledAt,
      name: before.name,
      phone: before.phone,
    };
  }

  private async applyUserChange(
    actorId: string,
    id: string,
    dto: UpdateUserAdminDto,
    before: { role: UserRole; disabledAt: Date | null },
  ) {
    const user = await this.prisma.user.update({
      where: { id },
      data: {
        ...(dto.role && { role: dto.role }),
        ...(dto.role && {
          totpRequired: PRIVILEGED_ROLES.includes(dto.role),
        }),
        ...(dto.disabled !== undefined && {
          disabledAt: dto.disabled ? new Date() : null,
          // Restoring clears the end too; suspending again replaces it, so an
          // indefinite suspension never inherits an old one's lift date.
          disabledUntil:
            dto.disabled && dto.disabled_for_days
              ? new Date(Date.now() + dto.disabled_for_days * 24 * 60 * 60_000)
              : null,
        }),
      },
    });

    await this.trace(
      actorId,
      dto.disabled === undefined ? 'user_role_changed' : 'user_access_changed',
      {
        user_id: id,
        reason: dto.reason ?? null,
        ...(dto.role && {
          role_from: before.role,
          role_to: dto.role,
        }),
        ...(dto.disabled !== undefined && {
          disabled_from: before.disabledAt !== null,
          disabled_to: dto.disabled,
          disabled_for_days: dto.disabled_for_days ?? null,
        }),
      },
      // Granting a privileged role or locking an account out are the two
      // entries an incident review actually goes looking for.
      dto.disabled === true ||
        (dto.role !== undefined && PRIVILEGED_ROLES.includes(dto.role))
        ? AuditSeverity.WARNING
        : AuditSeverity.INFO,
    );

    return this.serializeAdminUser(user);
  }

  async updateProduct(
    actorId: string,
    id: string,
    dto: UpdateProductAdminDto,
  ) {
    if (
      dto.status === undefined &&
      dto.is_featured === undefined &&
      dto.show_in_feed === undefined
    ) {
      throw new BadRequestException({
        code: 'NOTHING_TO_CHANGE',
        message: 'Send a status or a curation flag to change',
      });
    }
    const before = await this.prisma.product.findUnique({
      where: { id },
      select: { status: true, isFeatured: true, showInFeed: true },
    });
    if (!before) throw new NotFoundException('Product not found');

    const product = await this.prisma.product.update({
      where: { id },
      data: {
        ...(dto.status && { status: dto.status }),
        ...(dto.is_featured !== undefined && { isFeatured: dto.is_featured }),
        ...(dto.show_in_feed !== undefined && { showInFeed: dto.show_in_feed }),
      },
      include: PRODUCT_CARD_INCLUDE,
    });

    await this.trace(actorId, 'product_curated', {
      product_id: id,
      reason: dto.reason ?? null,
      ...(dto.status && { status_from: before.status, status_to: dto.status }),
      ...(dto.is_featured !== undefined && {
        featured_from: before.isFeatured,
        featured_to: dto.is_featured,
      }),
      ...(dto.show_in_feed !== undefined && {
        in_feed_from: before.showInFeed,
        in_feed_to: dto.show_in_feed,
      }),
    });

    return serializeProduct(product);
  }

  /**
   * The last thirty days at a glance.
   *
   * Revenue is item value on realised sub-orders — the same definition the
   * headline figure in `stats` uses. It used to be the grand total of every
   * order placed, cancelled and unpaid ones included, so the two numbers on
   * the same console disagreed and the larger one was wrong. The series has a
   * point for every day, in order, by the Damascus calendar.
   */
  async analytics() {
    const now = new Date();
    const since = new Date(now.getTime() - 30 * 24 * 60 * 60_000);
    const [orders, subOrders, users, products] = await Promise.all([
      this.prisma.order.count({ where: { createdAt: { gte: since } } }),
      this.prisma.sellerOrder.findMany({
        where: { createdAt: { gte: since }, status: { in: revenueStatuses } },
        select: { itemsSubtotal: true, currency: true, createdAt: true },
      }),
      this.prisma.user.count({ where: { createdAt: { gte: since } } }),
      this.prisma.product.count({ where: { createdAt: { gte: since } } }),
    ]);

    const buckets = new Map<string, Map<Currency, Money>>(
      daysIn({ start: since, end: now }).map((day) => [day, new Map()]),
    );
    const revenue = new Map<Currency, Money>();
    for (const sub of subOrders) {
      const label = dayLabel(sub.createdAt);
      const day = buckets.get(label) ?? new Map<Currency, Money>();
      const amount = Money.of(sub.itemsSubtotal, sub.currency);
      day.set(sub.currency, (day.get(sub.currency) ?? Money.zero(sub.currency)).plus(amount));
      buckets.set(label, day);
      revenue.set(sub.currency, (revenue.get(sub.currency) ?? Money.zero(sub.currency)).plus(amount));
    }

    return {
      period: '30d',
      new_users: users,
      new_products: products,
      orders_count: orders,
      revenue: [...revenue.values()].map((amount) => amount.toJSON()),
      series: [...buckets.entries()]
        .sort(([a], [b]) => a.localeCompare(b))
        .map(([label, value]) => ({
          label,
          value: [...value.values()].map((amount) => amount.toJSON()),
        })),
    };
  }

  async financials() {
    const [revenue, refunds, payments, ledger] = await Promise.all([
      // Gross revenue counts only revenue-bearing sub-orders. The old query
      // summed every order row with no status filter at all, so cancelled and
      // unpaid orders inflated the figure.
      this.prisma.sellerOrder.groupBy({
        by: ['currency'],
        where: { status: { in: revenueStatuses } },
        _sum: { itemsSubtotal: true },
      }),
      this.prisma.sellerOrder.groupBy({
        by: ['currency'],
        where: {
          status: {
            in: [SellerOrderStatus.REFUNDED, SellerOrderStatus.REFUND_PENDING],
          },
        },
        _sum: { itemsSubtotal: true },
      }),
      this.prisma.payment.groupBy({
        by: ['status', 'currency'],
        _sum: { capturedAmount: true },
        _count: { _all: true },
      }),
      // The **real** book of record, not `FinancialLedgerEntry`.
      //
      // That table is a single-entry leftover, and only `CommissionsService`
      // still writes to it — so this screen, which calls itself "the last 50
      // financial movements", was showing commissions and nothing else. Every
      // wallet spend, refund, dispute hold, courier settlement, loyalty
      // accrual and payout was missing, and an operator reading it had no way
      // to tell that from a quiet day.
      //
      // Read from the journal instead: an entry with its lines, so a row can
      // say what moved and between which accounts.
      this.prisma.journalEntry.findMany({
        orderBy: { occurredAt: 'desc' },
        take: 50,
        include: {
          lines: {
            include: { account: { select: { code: true } } },
          },
        },
      }),
    ]);

    const grossByCurrency = new Map<Currency, Money>();
    for (const row of revenue) {
      grossByCurrency.set(
        row.currency,
        Money.of(row._sum.itemsSubtotal ?? 0, row.currency),
      );
    }
    const net = [...grossByCurrency.entries()].map(([currency, gross]) => {
      const refunded = refunds.find((row) => row.currency === currency);
      return gross
        .minus(Money.of(refunded?._sum.itemsSubtotal ?? 0, currency))
        .toJSON();
    });

    return {
      gross_revenue: totalsByCurrency(revenue),
      refunds: totalsByCurrency(refunds),
      net_revenue: net,
      payments: payments.map((payment) => ({
        status: payment.status.toLowerCase(),
        currency: payment.currency,
        amount: Money.of(
          payment._sum.capturedAmount ?? 0,
          payment.currency,
        ).toJSON(),
        count: payment._count._all,
      })),
      ledger: ledger.map((entry) => {
        // A journal entry balances, so either side is its size; the debits
        // are the conventional one to report.
        const currency = entry.lines[0]?.currency ?? Currency.SYP;
        const amount = entry.lines
          .filter((line) => line.direction === LedgerDirection.DEBIT)
          .reduce(
            (total, line) => total.plus(Money.of(line.amount, line.currency)),
            Money.zero(currency),
          );

        return {
          id: entry.id,
          type: entry.type.toLowerCase(),
          amount: amount.toJSON(),
          currency,
          description: entry.description,
          // What the movement actually touched, which the old single-entry
          // row could not express at all.
          accounts: entry.lines.map((line) => ({
            code: line.account.code.toLowerCase(),
            direction: line.direction.toLowerCase(),
            amount: Money.of(line.amount, line.currency).toJSON(),
          })),
          /// Set when this entry undoes another, so a reversal never reads as
          /// a fresh movement on the operator's screen.
          reverses_id: entry.reversesId,
          order_id: entry.orderId,
          seller_order_id: entry.sellerOrderId,
          created_at: entry.occurredAt.toISOString(),
        };
      }),
    };
  }

  /**
   * The commission screen, as one list.
   *
   * Rules and ledger entries used to come back as two sibling arrays, and the
   * console — which renders one list per screen — showed whichever array it
   * found first and silently dropped the other. So the entries an operator
   * needs to mark paid were the half that never appeared. They are one list
   * now, each row saying which kind it is, and the settlement action offers
   * itself only on the ledger rows.
   */
  async commissions(query: AdminListQueryDto = new AdminListQueryDto()) {
    const ledgerStatus = statusIn(CommissionStatus, query.status);
    const ledgerWhere: Prisma.CommissionLedgerWhereInput = ledgerStatus
      ? { status: ledgerStatus }
      : {};

    const [rules, ledgers, ledgerCount, pendingAgg] = await Promise.all([
      this.prisma.commissionRule.findMany({ orderBy: { createdAt: 'desc' } }),
      this.prisma.commissionLedger.findMany({
        where: ledgerWhere,
        orderBy: { createdAt: 'desc' },
        skip: this.skip(query),
        take: query.limit,
      }),
      this.prisma.commissionLedger.count({ where: ledgerWhere }),
      this.prisma.commissionLedger.aggregate({
        _sum: { commission: true },
        where: { status: CommissionStatus.PENDING },
      }),
    ]);

    // Rules ride on the first page only; they are a short, stable list that an
    // operator reads once, not a queue she pages through.
    const ruleRows =
      query.page === 1
        ? rules.map((rule) => ({
            id: rule.id,
            kind: 'rule',
            name: rule.name,
            rate_bps: rule.rateBps,
            category: rule.category,
            seller_tier: rule.sellerTier,
            status: rule.active ? 'ACTIVE' : 'ARCHIVED',
          }))
        : [];

    const ledgerRows = ledgers.map((entry) => ({
      id: entry.id,
      kind: 'ledger',
      seller_id: entry.sellerId,
      gross: entry.gross,
      commission: entry.commission,
      net: entry.net,
      status: entry.status,
      created_at: entry.createdAt.toISOString(),
    }));

    // The rules ride along on page one, so they count toward the total too —
    // otherwise the console's "showing 8 of 68" describes eight rows of which
    // three are not in the sixty-eight.
    //
    // Paging, though, is over the ledger alone: the rules are extra rows on
    // page one, not slots taken from it. Counting them toward `has_more` told
    // the console there was a next page when every ledger row had already
    // been shown, and the page it then asked for came back empty.
    return {
      ...pageOf<Record<string, unknown>>(
        [...ruleRows, ...ledgerRows],
        ledgerCount + rules.length,
        query,
      ),
      has_more: query.page * query.limit < ledgerCount,
      pending_commission: (pendingAgg._sum.commission ?? 0).toString(),
      rules_count: rules.length,
    };
  }

  async createCommissionRule(actorId: string, dto: CreateCommissionRuleDto) {
    const rule = await this.prisma.commissionRule.create({
      data: {
        name: dto.name,
        rateBps: dto.rate_bps,
        category: dto.category,
        sellerTier: dto.seller_tier,
      },
    });
    await this.trace(
      actorId,
      'commission_rule_created',
      {
        rule_id: rule.id,
        name: rule.name,
        rate_bps: rule.rateBps,
        category: rule.category,
        seller_tier: rule.sellerTier,
      },
      AuditSeverity.WARNING,
    );
    return rule;
  }

  /** Whether a settlement may be asked for at all; see `checkUserChange`. */
  async checkCommissionLedgerChange(id: string, dto: UpdateCommissionLedgerDto) {
    const before = await this.prisma.commissionLedger.findUnique({
      where: { id },
      select: { status: true, sellerId: true, commission: true, net: true },
    });
    if (!before) throw new NotFoundException('Commission entry not found');
    await assertCommissionLedgerChange(this.prisma, id, before.status, dto.status);
    if (before.status === dto.status) {
      throw new BadRequestException({
        code: 'NOTHING_TO_CHANGE',
        message: `This entry is already ${dto.status.toLowerCase()}`,
      });
    }
    return before;
  }

  /**
   * What a setting has been, newest first. A version written while the
   * setting was sensitive lists without its value — the history is read by
   * the same people as the list, and the list masks it.
   */
  async systemSettingHistory(key: string) {
    const versions = await this.prisma.systemSettingVersion.findMany({
      where: { settingKey: key },
      orderBy: { createdAt: 'desc' },
      take: 50,
    });
    if (versions.length === 0) {
      throw new NotFoundException('No history for this setting');
    }
    const names = await this.staffNames(versions.map((v) => v.changedBy));
    return {
      key,
      items: versions.map((version, index) => ({
        id: version.id,
        value: version.sensitive ? null : version.value,
        sensitive: version.sensitive,
        changed_by: version.changedBy,
        changed_by_name: version.changedBy
          ? (names.get(version.changedBy) ?? null)
          : null,
        restored_from: version.restoredFrom,
        current: index === 0,
        created_at: version.createdAt.toISOString(),
      })),
    };
  }

  /** The version a rollback would restore, checked to belong to [key]. */
  async systemSettingVersion(key: string, versionId: string) {
    const version = await this.prisma.systemSettingVersion.findUnique({
      where: { id: versionId },
    });
    if (!version || version.settingKey !== key) {
      throw new NotFoundException('Version not found for this setting');
    }
    const latest = await this.prisma.systemSettingVersion.findFirst({
      where: { settingKey: key },
      orderBy: { createdAt: 'desc' },
      select: { id: true },
    });
    if (latest?.id === version.id) {
      throw new BadRequestException({
        code: 'ALREADY_CURRENT',
        message: 'This is already the current value',
      });
    }
    return version;
  }

  /** Whether writing this key touches a value flagged sensitive. */
  async settingIsSensitive(dto: UpsertSystemSettingDto): Promise<boolean> {
    if (dto.sensitive === true) return true;
    const existing = await this.prisma.systemSetting.findUnique({
      where: { key: dto.key.trim() },
      select: { sensitive: true },
    });
    return existing?.sensitive === true;
  }

  async updateCommissionLedger(
    actorId: string,
    id: string,
    dto: UpdateCommissionLedgerDto,
  ) {
    const before = await this.prisma.commissionLedger.findUnique({
      where: { id },
      select: { status: true, sellerId: true, commission: true },
    });
    if (!before) throw new NotFoundException('Commission entry not found');
    await assertCommissionLedgerChange(this.prisma, id, before.status, dto.status);
    if (before.status === dto.status) {
      throw new BadRequestException({
        code: 'NOTHING_TO_CHANGE',
        message: `This entry is already ${dto.status.toLowerCase()}`,
      });
    }

    // Conditional on the status that was checked: two operators settling
    // the same entry at once must not both pass the guard and both write.
    const moved = await this.prisma.commissionLedger.updateMany({
      where: { id, status: before.status },
      data: {
        status: dto.status,
        ...(dto.status === CommissionStatus.PAID && { paidAt: new Date() }),
      },
    });
    if (moved.count === 0) {
      throw new ConflictException({
        code: 'COMMISSION_CHANGED_CONCURRENTLY',
        message: 'This entry was changed by someone else — reload and try again',
      });
    }
    const entry = await this.prisma.commissionLedger.findUniqueOrThrow({
      where: { id },
    });
    await this.trace(
      actorId,
      'commission_ledger_updated',
      {
        ledger_id: id,
        seller_id: before.sellerId,
        commission: before.commission.toString(),
        status_from: before.status,
        status_to: dto.status,
      },
      // Marking commission paid is a money statement; it gets the same weight
      // as a settlement in the ledger's own trail.
      dto.status === CommissionStatus.PAID
        ? AuditSeverity.WARNING
        : AuditSeverity.INFO,
    );
    return entry;
  }

  async support(query: AdminListQueryDto = new AdminListQueryDto()) {
    const where: Prisma.SupportTicketWhereInput = {
      ...(statusIn(SupportTicketStatus, query.status) && {
        status: statusIn(SupportTicketStatus, query.status),
      }),
      ...(query.q && {
        OR: [
          { subject: { contains: query.q, mode: 'insensitive' } },
          { user: { name: { contains: query.q, mode: 'insensitive' } } },
          { user: { phone: { contains: query.q } } },
        ],
      }),
    };

    const filter = statusIn(SupportTicketStatus, query.status);
    const archived =
      filter === SupportTicketStatus.RESOLVED ||
      filter === SupportTicketStatus.CLOSED;

    const [tickets, total, open] = await Promise.all([
      this.prisma.supportTicket.findMany({
        where,
        // The live queue is worked oldest-first within a priority, and the
        // tickets waiting on support (`OPEN`) come before those waiting on
        // her. Sorted newest-first, the customer who had waited longest was
        // the one furthest down. The archive reads the other way round.
        orderBy: archived
          ? [{ updatedAt: 'desc' }]
          : [
              { priority: 'desc' },
              { status: 'asc' },
              { lastMessageAt: { sort: 'asc', nulls: 'first' } },
            ],
        skip: this.skip(query),
        take: query.limit,
        include: {
          user: true,
          _count: { select: { messages: true } },
          // The recent exchange, so an agent answers what was actually said
          // rather than a subject line. Bounded: a long thread is read in
          // its last turns.
          messages: {
            orderBy: { createdAt: 'desc' },
            take: SUPPORT_CONVERSATION_TAIL,
            select: { body: true, authorId: true, internal: true },
          },
        },
      }),
      this.prisma.supportTicket.count({ where }),
      this.prisma.supportTicket.count({
        where: { status: { in: ['OPEN', 'PENDING'] } },
      }),
    ]);
    const owners = await this.staffNames(
      tickets.map((ticket) => ticket.assignedTo),
    );
    return {
      ...pageOf(
        tickets.map((ticket) => ({
          ...this.serializeSupportTicket(ticket),
          assigned_name: ticket.assignedTo
            ? (owners.get(ticket.assignedTo) ?? null)
            : null,
        })),
        total,
        query,
      ),
      open,
    };
  }

  /**
   * Taking a ticket, or putting it back.
   *
   * Race-safe by construction: the claim is one conditional write, so of two
   * agents pressing «استلمتُها» in the same second exactly one owns it and
   * the other is told who does. A lead may take a ticket over or release
   * somebody else's — a ticket owned by an agent on leave must not be stuck.
   */
  async claimSupportTicket(
    actor: { id: string; role: UserRole },
    id: string,
    claim: boolean,
  ) {
    const isLead = SUPPORT_LEAD_ROLES.includes(actor.role);
    const before = await this.prisma.supportTicket.findUnique({
      where: { id },
      select: { assignedTo: true, userId: true },
    });
    if (!before) throw new NotFoundException('Support ticket not found');
    const ownedByOther =
      before.assignedTo !== null && before.assignedTo !== actor.id;

    if (!claim) {
      if (before.assignedTo === null) return;
      if (ownedByOther && !isLead) {
        throw new ForbiddenException({
          code: 'TICKET_NOT_YOURS',
          message: 'Only its owner or a support lead can release this ticket',
        });
      }
      await this.prisma.supportTicket.updateMany({
        where: { id, assignedTo: before.assignedTo },
        data: { assignedTo: null },
      });
    } else {
      if (before.assignedTo === actor.id) return;
      const taken = await this.prisma.supportTicket.updateMany({
        where: {
          id,
          ...(isLead ? {} : { assignedTo: null }),
        },
        data: { assignedTo: actor.id },
      });
      if (taken.count === 0) {
        throw new ConflictException({
          code: 'TICKET_ALREADY_CLAIMED',
          message: 'Another agent has already taken this ticket',
        });
      }
    }

    await this.trace(actor.id, claim ? 'support_ticket_claimed' : 'support_ticket_released', {
      ticket_id: id,
      subject_user_id: before.userId,
      owner_from: before.assignedTo,
      owner_to: claim ? actor.id : null,
    });
  }

  async updateSupportTicket(
    actorId: string,
    id: string,
    dto: UpdateSupportTicketDto,
  ) {
    const before = await this.prisma.supportTicket.findUnique({
      where: { id },
      select: { status: true, priority: true, userId: true },
    });
    if (!before) throw new NotFoundException('Support ticket not found');

    const ticket = await this.prisma.supportTicket.update({
      where: { id },
      data: {
        ...(dto.status && { status: dto.status }),
        ...(dto.priority && { priority: dto.priority }),
      },
      // The serializer reads the name and number off the account; without
      // them the row the console swaps in after a save lost both.
      include: { user: true, _count: { select: { messages: true } } },
    });
    await this.trace(actorId, 'support_ticket_updated', {
      ticket_id: id,
      subject_user_id: before.userId,
      ...(dto.status && { status_from: before.status, status_to: dto.status }),
      ...(dto.priority && {
        priority_from: before.priority,
        priority_to: dto.priority,
      }),
      ...(dto.reply?.trim() && { replied: true }),
    });
    return this.serializeSupportTicket(ticket);
  }

  async moderation(query: AdminListQueryDto = new AdminListQueryDto()) {
    const where: Prisma.ModerationCaseWhereInput = {
      ...(statusIn(ModerationStatus, query.status) && {
        status: statusIn(ModerationStatus, query.status),
      }),
      ...(query.q && {
        OR: [
          { reason: { contains: query.q, mode: 'insensitive' } },
          { targetType: { contains: query.q, mode: 'insensitive' } },
        ],
      }),
    };

    const [cases, total, open] = await Promise.all([
      this.prisma.moderationCase.findMany({
        where,
        orderBy: { createdAt: 'desc' },
        skip: this.skip(query),
        take: query.limit,
      }),
      this.prisma.moderationCase.count({ where }),
      this.prisma.moderationCase.count({ where: { status: 'OPEN' } }),
    ]);
    return {
      ...pageOf(
        cases.map((item) => this.serializeModerationCase(item)),
        total,
        query,
      ),
      open,
    };
  }

  async updateModeration(
    actorId: string,
    id: string,
    dto: UpdateModerationCaseDto,
    /** What the decision did to the target; see `ModerationDecisionService`. */
    enforcement: string = 'none',
  ) {
    const before = await this.prisma.moderationCase.findUnique({
      where: { id },
      select: { status: true, targetType: true, targetId: true },
    });
    if (!before) throw new NotFoundException('Moderation case not found');

    const moderationCase = await this.prisma.moderationCase.update({
      where: { id },
      data: {
        status: dto.status,
        resolution: dto.resolution,
        // Whoever decided it owns the decision.
        assignedTo: actorId,
      },
    });
    await this.trace(
      actorId,
      'moderation_case_decided',
      {
        case_id: id,
        target_type: before.targetType,
        target_id: before.targetId,
        status_from: before.status,
        status_to: dto.status,
        resolution: dto.resolution ?? null,
        enforcement,
      },
      AuditSeverity.WARNING,
    );
    return this.serializeModerationCase(moderationCase);
  }

  async reports(query: AdminListQueryDto = new AdminListQueryDto()) {
    const reportStatus = statusIn(ReportStatus, query.status);
    const where: Prisma.AdminReportWhereInput = reportStatus
      ? { status: reportStatus }
      : {};

    const [reports, total, open] = await Promise.all([
      this.prisma.adminReport.findMany({
        where,
        orderBy: { createdAt: 'desc' },
        skip: this.skip(query),
        take: query.limit,
      }),
      this.prisma.adminReport.count({ where }),
      this.prisma.adminReport.count({ where: { status: ReportStatus.OPEN } }),
    ]);
    return {
      ...pageOf(
        reports.map((report) => this.serializeAdminReport(report)),
        total,
        query,
      ),
      open,
    };
  }

  async updateReport(actorId: string, id: string, dto: UpdateReportDto) {
    const before = await this.prisma.adminReport.findUnique({
      where: { id },
      select: { status: true, type: true, title: true },
    });
    if (!before) throw new NotFoundException('Report not found');

    const report = await this.prisma.adminReport.update({
      where: { id },
      data: {
        status: dto.status,
        ...(dto.status === ReportStatus.RESOLVED && { resolvedAt: new Date() }),
      },
    });
    await this.trace(actorId, 'report_decided', {
      report_id: id,
      report_type: before.type,
      title: before.title,
      status_from: before.status,
      status_to: dto.status,
    });
    return this.serializeAdminReport(report);
  }

  private auditWhere(query: AdminAuditQueryDto): Prisma.AuditLogWhereInput {
    const severity = statusIn(AuditSeverity, query.status);
    const createdAt: Prisma.DateTimeFilter = {
      ...(query.from && { gte: new Date(query.from) }),
      ...(query.to && { lte: new Date(query.to) }),
    };
    return {
      ...(severity && { severity }),
      ...(query.category && { category: query.category }),
      ...(query.actor_id && { actorId: query.actor_id }),
      // The indexed column first, then the older lines that only carried
      // the subject inside their metadata.
      ...(query.target_id && {
        OR: [
          { targetId: query.target_id },
          { metadata: { path: ['user_id'], equals: query.target_id } },
          { metadata: { path: ['order_id'], equals: query.target_id } },
          { metadata: { path: ['ticket_id'], equals: query.target_id } },
          { metadata: { path: ['case_id'], equals: query.target_id } },
        ],
      }),
      ...(Object.keys(createdAt).length > 0 && { createdAt }),
      ...(query.q && {
        AND: [
          {
            OR: [
              { action: { contains: query.q, mode: 'insensitive' } },
              { category: { contains: query.q, mode: 'insensitive' } },
              { actor: { name: { contains: query.q, mode: 'insensitive' } } },
            ],
          },
        ],
      }),
    };
  }

  private serializeAuditLog(log: {
    id: string;
    action: string;
    category: string;
    outcome: string;
    severity: AuditSeverity;
    actorId: string | null;
    actor?: { name: string } | null;
    targetType: string | null;
    targetId: string | null;
    ipAddress: string | null;
    metadata: Prisma.JsonValue;
    createdAt: Date;
    chainSeq: bigint | null;
    rowHash: string | null;
  }) {
    return {
      id: log.id,
      action: log.action,
      category: log.category,
      outcome: log.outcome,
      severity: log.severity.toLowerCase(),
      actor_id: log.actorId,
      actor_name: log.actor?.name ?? null,
      target_type: log.targetType,
      target_id: log.targetId,
      ip_address: log.ipAddress,
      metadata: log.metadata,
      created_at: log.createdAt.toISOString(),
      // A string: a JSON number cannot carry a bigint past 2^53.
      chain_seq: log.chainSeq?.toString() ?? null,
      row_hash: log.rowHash,
    };
  }

  async auditLogs(query: AdminAuditQueryDto = new AdminAuditQueryDto()) {
    const where = this.auditWhere(query);
    const [logs, total] = await Promise.all([
      this.prisma.auditLog.findMany({
        where,
        orderBy: { createdAt: 'desc' },
        skip: this.skip(query),
        take: query.limit,
        include: { actor: { select: { name: true } } },
      }),
      this.prisma.auditLog.count({ where }),
    ]);
    return pageOf(
      logs.map((log) => this.serializeAuditLog(log)),
      total,
      query,
    );
  }

  /**
   * Walks the whole hash chain and says whether it still closes.
   *
   * Three ways it can fail, each reported by the first line where it does:
   *  - `altered`: a line's stored hash no longer matches its own fields —
   *    it was edited after it was written.
   *  - `broken`: a line does not point at the line before it — one was
   *    slipped in, or removed without leaving its tombstone.
   *  - `unexplained_removal`: a line was removed that the retention policy
   *    would not have removed (anything but INFO, or under 400 days old).
   *
   * `head_hash` is the hash of the newest line. Written down somewhere
   * outside the database, it lets a later check prove the chain was not
   * rewritten from the start — the one thing a chain inside the database
   * cannot prove about itself.
   */
  async verifyAuditChain() {
    const [row] = await this.prisma.$queryRaw<
      Array<{
        live: bigint;
        pruned: bigint;
        unchained: bigint;
        altered_at: bigint | null;
        broken_at: bigint | null;
        unexplained_removal_at: bigint | null;
        head_seq: bigint | null;
        head_hash: string | null;
        oldest_at: Date | null;
      }>
    >`
      WITH chain AS (
        SELECT a."chain_seq", a."row_hash", a."prev_hash",
               "audit_row_hash"(a."prev_hash", a) AS recomputed,
               false AS pruned, a."severity", a."created_at",
               NULL::timestamp AS pruned_at
          FROM "audit_logs" a
         WHERE a."chain_seq" IS NOT NULL
        UNION ALL
        SELECT p."chain_seq", p."row_hash", NULL, p."row_hash",
               true, p."severity", p."created_at", p."pruned_at"
          FROM "audit_log_pruned" p
      ),
      ordered AS (
        SELECT *,
               lag("row_hash") OVER (ORDER BY "chain_seq") AS expected_prev,
               row_number() OVER (ORDER BY "chain_seq") AS rn
          FROM chain
      )
      SELECT
        count(*) FILTER (WHERE NOT pruned) AS live,
        count(*) FILTER (WHERE pruned) AS pruned,
        (SELECT count(*) FROM "audit_logs" WHERE "chain_seq" IS NULL OR "row_hash" IS NULL) AS unchained,
        min("chain_seq") FILTER (
          WHERE NOT pruned AND "row_hash" IS DISTINCT FROM recomputed
        ) AS altered_at,
        min("chain_seq") FILTER (
          WHERE NOT pruned AND rn > 1 AND "prev_hash" IS DISTINCT FROM expected_prev
        ) AS broken_at,
        min("chain_seq") FILTER (
          WHERE pruned AND (
            "severity" <> 'INFO'
            OR "created_at" > "pruned_at" - interval '399 days'
          )
        ) AS unexplained_removal_at,
        max("chain_seq") AS head_seq,
        (array_agg("row_hash" ORDER BY "chain_seq" DESC))[1] AS head_hash,
        min("created_at") FILTER (WHERE NOT pruned) AS oldest_at
      FROM ordered
    `;
    const seq = (value: bigint | null) => (value === null ? null : value.toString());
    const intact =
      row.altered_at === null &&
      row.broken_at === null &&
      row.unexplained_removal_at === null &&
      Number(row.unchained) === 0;
    return {
      intact,
      lines: Number(row.live),
      pruned: Number(row.pruned),
      unchained: Number(row.unchained),
      altered_at: seq(row.altered_at),
      broken_at: seq(row.broken_at),
      unexplained_removal_at: seq(row.unexplained_removal_at),
      head_seq: seq(row.head_seq),
      head_hash: row.head_hash,
      oldest_at: row.oldest_at?.toISOString() ?? null,
      checked_at: new Date().toISOString(),
    };
  }

  /**
   * The trail as a spreadsheet, hashes included — so a copy taken today can
   * be checked line by line against the database later.
   */
  async exportAuditLogs(actorId: string, query: AdminAuditQueryDto) {
    const where = this.auditWhere(query);
    const logs = await this.prisma.auditLog.findMany({
      where,
      orderBy: { createdAt: 'desc' },
      take: AUDIT_EXPORT_LIMIT,
      include: { actor: { select: { name: true } } },
    });
    const header = [
      'chain_seq',
      'created_at',
      'severity',
      'category',
      'action',
      'outcome',
      'actor_id',
      'actor_name',
      'target_type',
      'target_id',
      'ip_address',
      'metadata',
      'row_hash',
    ];
    const lines = logs.map((log) =>
      [
        log.chainSeq?.toString() ?? '',
        log.createdAt.toISOString(),
        log.severity,
        log.category,
        log.action,
        log.outcome,
        log.actorId ?? '',
        log.actor?.name ?? '',
        log.targetType ?? '',
        log.targetId ?? '',
        log.ipAddress ?? '',
        log.metadata === null ? '' : JSON.stringify(log.metadata),
        log.rowHash ?? '',
      ]
        .map(csvCell)
        .join(','),
    );

    // Taking the trail away is itself something the trail should say.
    await this.trace(
      actorId,
      'audit_log_exported',
      {
        rows: logs.length,
        truncated: logs.length === AUDIT_EXPORT_LIMIT,
        filters: {
          severity: query.status ?? null,
          category: query.category ?? null,
          actor_id: query.actor_id ?? null,
          target_id: query.target_id ?? null,
          from: query.from ?? null,
          to: query.to ?? null,
          q: query.q ?? null,
        },
      },
      AuditSeverity.WARNING,
    );

    const stamp = new Date().toISOString().slice(0, 10);
    return {
      filename: `ohara-audit-${stamp}.csv`,
      contentType: 'text/csv; charset=utf-8',
      // The byte-order mark makes Excel read Arabic names as UTF-8.
      buffer: Buffer.concat([
        Buffer.from([0xef, 0xbb, 0xbf]),
        Buffer.from([header.join(','), ...lines].join('\r\n'), 'utf8'),
      ]),
    };
  }

  async systemSettings() {
    const settings = await this.prisma.systemSetting.findMany({
      orderBy: { key: 'asc' },
    });
    return {
      items: settings.map((setting) => ({
        id: setting.id,
        key: setting.key,
        // A setting flagged sensitive holds a credential or a rate that is not
        // for every operator's screen. Listing it is fine; printing it is not.
        value: setting.sensitive ? null : setting.value,
        sensitive: setting.sensitive,
        updated_by: setting.updatedBy,
        updated_at: setting.updatedAt.toISOString(),
      })),
      total: settings.length,
    };
  }

  async upsertSystemSetting(
    actorId: string,
    dto: UpsertSystemSettingDto,
    /** The version a rollback restores; recorded on the new version. */
    restoredFrom?: string,
  ) {
    // `@Allow()` lets any JSON through, including none at all; a missing
    // value reached Prisma as a required column left empty and came back 500.
    if (dto.value === undefined || dto.value === null) {
      throw new BadRequestException({
        code: 'SETTING_VALUE_REQUIRED',
        message: 'A setting needs a value',
      });
    }
    const key = dto.key.trim();
    if (!key) {
      throw new BadRequestException({
        code: 'SETTING_KEY_REQUIRED',
        message: 'A setting needs a key',
      });
    }
    dto = { ...dto, key };
    const before = await this.prisma.systemSetting.findUnique({
      where: { key: dto.key },
      select: { sensitive: true },
    });

    // The setting and its version together, so the history never misses a
    // value the setting held.
    const setting = await this.prisma.$transaction(async (tx) => {
      const written = await tx.systemSetting.upsert({
        where: { key: dto.key },
        create: {
          key: dto.key,
          value: dto.value as Prisma.InputJsonValue,
          sensitive: dto.sensitive ?? false,
          updatedBy: actorId,
        },
        update: {
          value: dto.value as Prisma.InputJsonValue,
          sensitive: dto.sensitive,
          updatedBy: actorId,
        },
      });
      await tx.systemSettingVersion.create({
        data: {
          settingKey: written.key,
          value: written.value as Prisma.InputJsonValue,
          sensitive: written.sensitive,
          changedBy: actorId,
          restoredFrom: restoredFrom ?? null,
        },
      });
      return written;
    });
    await this.trace(
      actorId,
      'system_setting_changed',
      {
        key: dto.key,
        created: before === null,
        ...(restoredFrom && { restored_from: restoredFrom }),
        // The value itself is deliberately absent for a sensitive key: the
        // audit log is read by more people than the setting is.
        ...(setting.sensitive ? {} : { value: setting.value }),
      },
      AuditSeverity.WARNING,
    );
    // The same shape the list speaks, and the same masking: the response to a
    // write is read by whatever logs the response.
    return {
      id: setting.id,
      key: setting.key,
      value: setting.sensitive ? null : setting.value,
      sensitive: setting.sensitive,
      updated_by: setting.updatedBy,
      updated_at: setting.updatedAt.toISOString(),
    };
  }

  /** Names for a page of owner ids, in one query. */
  private async staffNames(ids: Array<string | null>) {
    const wanted = [...new Set(ids.filter((id): id is string => !!id))];
    if (wanted.length === 0) return new Map<string, string>();
    const users = await this.prisma.user.findMany({
      where: { id: { in: wanted } },
      select: { id: true, name: true },
    });
    return new Map(users.map((user) => [user.id, user.name]));
  }

  /**
   * Lifts the suspensions whose time is up.
   *
   * One conditional write per account, re-checking the end it read: an
   * operator who extended or made a suspension indefinite a second ago must
   * not be overruled by a sweep that loaded the old date. An account its
   * owner deleted is never lifted — that `disabledAt` is not a suspension.
   */
  async liftExpiredSuspensions(now = new Date()): Promise<number> {
    const due = await this.prisma.user.findMany({
      where: {
        disabledAt: { not: null },
        disabledUntil: { lte: now },
        deletedAt: null,
      },
      select: { id: true, disabledUntil: true },
      take: 500,
    });
    let lifted = 0;
    for (const user of due) {
      const done = await this.prisma.user.updateMany({
        where: {
          id: user.id,
          disabledUntil: user.disabledUntil,
          deletedAt: null,
        },
        data: { disabledAt: null, disabledUntil: null },
      });
      if (done.count === 0) continue;
      lifted += 1;
      await this.audit.record({
        action: 'user_suspension_lifted',
        category: 'admin',
        outcome: 'success',
        severity: AuditSeverity.INFO,
        metadata: {
          user_id: user.id,
          scheduled_for: user.disabledUntil?.toISOString() ?? null,
        },
      });
    }
    return lifted;
  }

  async ensureProduct(id: string) {
    const product = await this.prisma.product.findUnique({ where: { id } });
    if (!product) throw new NotFoundException('Product not found');
    return product;
  }

  /**
   * `serializeUser` is the public shape — it is what a shopper sees on someone
   * else's profile, so it deliberately says nothing about suspension. The
   * console needs exactly that: without `disabled_at` the users screen cannot
   * tell an active account from a locked one, and the operator who just
   * suspended someone has no way to confirm it took.
   */
  private serializeAdminUser(user: Parameters<typeof serializeUser>[0] & {
    disabledAt?: Date | null;
    disabledUntil?: Date | null;
    totpRequired?: boolean;
  }) {
    return {
      ...serializeUser(user),
      disabled_at: user.disabledAt?.toISOString() ?? null,
      disabled_until: user.disabledUntil?.toISOString() ?? null,
      is_disabled: user.disabledAt != null,
      totp_required: user.totpRequired ?? false,
    };
  }

  /**
   * The three queues that used to answer in Prisma's own shape.
   *
   * `support`, `moderation` and `reports` returned their rows straight from
   * the client, so the console received `targetType`, `createdAt`, `lastMessageAt`
   * — and, on a ticket, the entire `user` record plus Prisma's `_count`. Every
   * other list on this controller speaks snake_case, and the console's record
   * mapper reads `created_at`, which is why these three rows alone showed no
   * date: the field was there under a name nobody was looking for.
   */
  /** The last turns of a ticket, oldest first, one labelled line each. */
  private supportConversation(ticket: {
    userId: string;
    messages: Array<{ body: string; authorId: string; internal: boolean }>;
  }): string {
    return [...ticket.messages]
      .reverse()
      .map((message) => {
        const who = message.internal
          ? 'ملاحظة داخلية'
          : message.authorId === ticket.userId
            ? 'الزبونة'
            : 'الدعم';
        return `${who}: ${message.body}`;
      })
      .join('\n\n');
  }

  private serializeSupportTicket(ticket: any) {
    return {
      id: ticket.id,
      subject: ticket.subject,
      status: ticket.status,
      priority: ticket.priority,
      category: ticket.category,
      user_id: ticket.userId,
      // The name and the number, because a support agent works from them —
      // and nothing else off the account.
      customer: ticket.user?.name ?? null,
      phone: ticket.user?.phone ?? null,
      assigned_to: ticket.assignedTo,
      // Since when she has been waiting on support — only while it is
      // support's turn. The console turns this into the age on the row.
      waiting_since:
        ticket.status === SupportTicketStatus.OPEN
          ? ((ticket.lastMessageAt ?? ticket.createdAt)?.toISOString() ?? null)
          : null,
      messages_count: ticket._count?.messages ?? 0,
      ...(Array.isArray(ticket.messages) && {
        conversation: this.supportConversation(ticket),
      }),
      last_message_at: ticket.lastMessageAt?.toISOString() ?? null,
      created_at: ticket.createdAt?.toISOString() ?? null,
      updated_at: ticket.updatedAt?.toISOString() ?? null,
    };
  }

  private serializeModerationCase(item: any) {
    return {
      id: item.id,
      // The reason is the case. Without it the console had nothing to title a
      // row with and fell back to the uuid, so a moderator read a queue of
      // thirty-six hex digits.
      reason: item.reason,
      target_type: item.targetType,
      target_id: item.targetId,
      reporter_id: item.reporterId,
      status: item.status,
      assigned_to: item.assignedTo,
      resolution: item.resolution,
      created_at: item.createdAt?.toISOString() ?? null,
      updated_at: item.updatedAt?.toISOString() ?? null,
    };
  }

  private serializeAdminReport(report: any) {
    return {
      id: report.id,
      title: report.title,
      type: report.type,
      status: report.status,
      payload: report.payload,
      created_by: report.createdBy,
      created_at: report.createdAt?.toISOString() ?? null,
      resolved_at: report.resolvedAt?.toISOString() ?? null,
    };
  }

  private serializeSellerApplication(application: any) {
    return {
      id: application.id,
      user: application.user ? serializeUser(application.user) : undefined,
      user_id: application.userId,
      status: application.status.toLowerCase(),
      /// What she applied to run — a reviewer reads a salon's application
      /// differently from a boutique's.
      business_kind: (application.user?.businessKind ?? 'STORE').toLowerCase(),
      business_name: application.businessName,
      legal_name: application.legalName,
      business_category: application.businessCategory,
      store_description: application.storeDescription,
      store_logo_url: application.storeLogoUrl,
      contact_phone: application.contactPhone,
      contact_email: application.contactEmail,
      business_address: application.businessAddress,
      warehouse_address: application.warehouseAddress,
      commercial_registration: application.commercialRegistration,
      government_id_url: application.governmentIdUrl,
      business_license_url: application.businessLicenseUrl,
      tax_id: application.taxId,
      bank_name: application.bankName,
      account_holder: application.accountHolder,
      iban: application.iban,
      payment_information: application.paymentInformation,
      shipping_methods: application.shippingMethods,
      return_policy: application.returnPolicy,
      product_categories: application.productCategories,
      years_experience: application.yearsExperience,
      website: application.website,
      social_media_links: application.socialMediaLinks,
      document_urls: application.documentUrls,
      review_reason: application.reviewReason,
      rejection_reason: application.rejectionReason,
      reviewed_by: application.reviewedBy,
      reviewed_at: application.reviewedAt?.toISOString() ?? null,
      submitted_at: application.submittedAt.toISOString(),
      updated_at: application.updatedAt.toISOString(),
      history: Array.isArray(application.history)
        ? application.history.map((entry: any) => ({
            id: entry.id,
            status: entry.status.toLowerCase(),
            reason: entry.reason,
            admin_id: entry.adminId,
            admin_name: entry.admin?.name,
            created_at: entry.createdAt.toISOString(),
          }))
        : undefined,
    };
  }

  private skip(query: AdminListQueryDto) {
    return (query.page - 1) * query.limit;
  }

  private formatTrend(current: number, previous: number) {
    if (previous === 0) return current === 0 ? '+0%' : '+100%';
    const change = ((current - previous) / previous) * 100;
    return this.formatPercent(change);
  }

  private formatPointTrend(current: number, previous: number) {
    return this.formatPercent(current - previous);
  }

  private formatPercent(value: number) {
    const rounded = Math.round(value * 10) / 10;
    const prefix = rounded >= 0 ? '+' : '';
    return `${prefix}${rounded}%`;
  }
}
