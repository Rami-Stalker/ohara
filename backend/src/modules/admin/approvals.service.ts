import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import {
  ApprovalStatus,
  AuditSeverity,
  CommissionStatus,
  Prisma,
  UserRole,
} from '@prisma/client';
import { AuthUser } from '../../common/decorators/current-user.decorator';
import { resolvePermissions } from '../../common/authorization/permission-resolver';
import { AppPermission } from '../../common/permissions';
import { PrismaService } from '../../prisma/prisma.service';
import { AuditService } from '../auth/audit.service';
import { PRIVILEGED_ROLES } from '../auth/totp/totp.service';
import { AdminService } from './admin.service';
import {
  AdminListQueryDto,
  UpdateCommissionLedgerDto,
  UpdateUserAdminDto,
  UpsertSystemSettingDto,
} from './dto/admin.dto';

/** How long a request waits before it lapses unanswered. */
export const APPROVAL_TTL_MS = 72 * 60 * 60_000;

export const ApprovalAction = {
  grantRole: 'user.grant_role',
  markCommissionPaid: 'commission.mark_paid',
  changeSensitiveSetting: 'setting.change_sensitive',
} as const;
type ApprovalActionKey = (typeof ApprovalAction)[keyof typeof ApprovalAction];

/**
 * Two people for the actions one person should not be able to take alone.
 *
 * Granting a staff role, declaring commission paid and changing a sensitive
 * setting each took effect the moment one operator pressed a button. A stolen
 * session, a mistake, or one person acting in bad faith was the whole
 * distance between the platform and a new administrator or money declared
 * settled.
 *
 * Those three now become a *request*, carried out only when a second person
 * who holds the same permission approves it. `SUPER_ADMIN` acts directly: it
 * is the root of trust, it is always behind an authenticator, and a rule the
 * only super administrator cannot satisfy would lock the platform out of its
 * own console on day one.
 *
 * Three properties, each enforced here and the first by the table as well:
 *   1. Nobody approves their own request.
 *   2. The approver must be allowed to take the action herself — approving
 *      is not a way to borrow a permission.
 *   3. What is approved is what was asked for: the request stores the
 *      payload, and approving runs that payload, re-checked at that moment.
 */
@Injectable()
export class ApprovalsService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly admin: AdminService,
    private readonly audit: AuditService,
  ) {}

  /** Whether this operator needs a second person for anything at all. */
  private needsSecondPerson(actor: AuthUser): boolean {
    return actor.role !== UserRole.SUPER_ADMIN;
  }

  // ── The three gates ───────────────────────────────────────────────────────

  /** An account change; held for approval when it grants a staff role. */
  async updateUser(actor: AuthUser, id: string, dto: UpdateUserAdminDto) {
    const grants = dto.role !== undefined && PRIVILEGED_ROLES.includes(dto.role);
    if (!grants || !this.needsSecondPerson(actor)) {
      return this.admin.updateUser(actor.id, id, dto);
    }
    const before = await this.admin.checkUserChange(actor.id, id, dto);
    return this.open(actor, {
      action: ApprovalAction.grantRole,
      permission: AppPermission.userManage,
      targetId: id,
      payload: { ...dto } as Prisma.InputJsonObject,
      summary: `${before.name}${before.phone ? ` (${before.phone})` : ''}: ${before.role} → ${dto.role}`,
      reason: dto.reason,
    });
  }

  /** A settlement; held for approval when it declares money paid. */
  async updateCommissionLedger(
    actor: AuthUser,
    id: string,
    dto: UpdateCommissionLedgerDto,
  ) {
    if (dto.status !== CommissionStatus.PAID || !this.needsSecondPerson(actor)) {
      return this.admin.updateCommissionLedger(actor.id, id, dto);
    }
    const before = await this.admin.checkCommissionLedgerChange(id, dto);
    return this.open(actor, {
      action: ApprovalAction.markCommissionPaid,
      permission: AppPermission.financeWrite,
      targetId: id,
      payload: { status: dto.status },
      summary: `${before.status} → ${dto.status} · ${before.commission.toString()} / ${before.net.toString()}`,
    });
  }

  /**
   * Puts back an earlier value of a setting.
   *
   * A rollback is a write like any other: a sensitive one waits for a second
   * person, and the value restored is the stored version's, not anything the
   * request could carry.
   */
  async rollbackSystemSetting(actor: AuthUser, key: string, versionId: string) {
    const version = await this.admin.systemSettingVersion(key, versionId);
    const dto: UpsertSystemSettingDto = {
      key,
      value: version.value,
      sensitive: version.sensitive,
    };
    if (
      !this.needsSecondPerson(actor) ||
      !(await this.admin.settingIsSensitive(dto))
    ) {
      return this.admin.upsertSystemSetting(actor.id, dto, version.id);
    }
    return this.open(actor, {
      action: ApprovalAction.changeSensitiveSetting,
      permission: AppPermission.authorizationManage,
      targetId: key,
      payload: {
        key,
        value: version.value as Prisma.InputJsonValue,
        sensitive: version.sensitive,
        restored_from: version.id,
      },
      summary: `${key} ↩`,
    });
  }

  /** A setting; held for approval when the value is flagged sensitive. */
  async upsertSystemSetting(actor: AuthUser, dto: UpsertSystemSettingDto) {
    if (
      !this.needsSecondPerson(actor) ||
      !(await this.admin.settingIsSensitive(dto))
    ) {
      return this.admin.upsertSystemSetting(actor.id, dto);
    }
    if (dto.value === undefined || dto.value === null) {
      throw new BadRequestException({
        code: 'SETTING_VALUE_REQUIRED',
        message: 'A setting needs a value',
      });
    }
    return this.open(actor, {
      action: ApprovalAction.changeSensitiveSetting,
      permission: AppPermission.authorizationManage,
      targetId: dto.key.trim(),
      payload: {
        key: dto.key.trim(),
        value: dto.value as Prisma.InputJsonValue,
        sensitive: dto.sensitive ?? true,
      },
      // The key and nothing else: the value is the secret.
      summary: dto.key.trim(),
    });
  }

  // ── The queue ─────────────────────────────────────────────────────────────

  private async open(
    actor: AuthUser,
    input: {
      action: ApprovalActionKey;
      permission: string;
      targetId: string;
      payload: Prisma.InputJsonObject;
      summary: string;
      reason?: string;
    },
  ) {
    // Lapsed requests still hold the "one open request" slot until somebody
    // looks; clear this target's before asking again.
    await this.prisma.adminApprovalRequest.updateMany({
      where: {
        action: input.action,
        targetId: input.targetId,
        status: ApprovalStatus.PENDING,
        expiresAt: { lte: new Date() },
      },
      data: { status: ApprovalStatus.EXPIRED },
    });

    let request;
    try {
      request = await this.prisma.adminApprovalRequest.create({
        data: {
          action: input.action,
          permission: input.permission,
          targetId: input.targetId,
          payload: input.payload,
          summary: input.summary,
          reason: input.reason?.trim() || null,
          requestedBy: actor.id,
          expiresAt: new Date(Date.now() + APPROVAL_TTL_MS),
        },
        include: { requester: { select: { name: true } } },
      });
    } catch (error) {
      if (
        error instanceof Prisma.PrismaClientKnownRequestError &&
        error.code === 'P2002'
      ) {
        throw new ConflictException({
          code: 'APPROVAL_ALREADY_PENDING',
          message: 'This change is already waiting for approval',
        });
      }
      throw error;
    }

    await this.audit.record({
      actorId: actor.id,
      action: 'approval_requested',
      category: 'admin',
      outcome: 'success',
      severity: AuditSeverity.WARNING,
      metadata: {
        request_id: request.id,
        requested_action: input.action,
        target_id: input.targetId,
      },
    });

    return { approval_required: true, request: this.serialize(request) };
  }

  async list(query: AdminListQueryDto = new AdminListQueryDto()) {
    // Read-time expiry: nothing sweeps this table, so the queue settles the
    // lapsed ones itself rather than showing them as waiting.
    await this.prisma.adminApprovalRequest.updateMany({
      where: { status: ApprovalStatus.PENDING, expiresAt: { lte: new Date() } },
      data: { status: ApprovalStatus.EXPIRED },
    });

    const status = (Object.values(ApprovalStatus) as string[]).includes(
      query.status ?? '',
    )
      ? (query.status as ApprovalStatus)
      : undefined;
    const where: Prisma.AdminApprovalRequestWhereInput = {
      ...(status && { status }),
      ...(query.q && {
        OR: [
          { summary: { contains: query.q, mode: 'insensitive' } },
          { action: { contains: query.q, mode: 'insensitive' } },
          { requester: { name: { contains: query.q, mode: 'insensitive' } } },
        ],
      }),
    };

    const [items, total, pending] = await Promise.all([
      this.prisma.adminApprovalRequest.findMany({
        where,
        orderBy: [{ status: 'asc' }, { createdAt: 'desc' }],
        skip: (query.page - 1) * query.limit,
        take: query.limit,
        include: {
          requester: { select: { name: true } },
          decider: { select: { name: true } },
        },
      }),
      this.prisma.adminApprovalRequest.count({ where }),
      this.prisma.adminApprovalRequest.count({
        where: { status: ApprovalStatus.PENDING },
      }),
    ]);
    return {
      items: items.map((item) => this.serialize(item)),
      page: query.page,
      limit: query.limit,
      total,
      has_more: query.page * query.limit < total,
      pending,
    };
  }

  async approve(actor: AuthUser, id: string, note?: string) {
    const request = await this.pending(id);

    if (request.requestedBy === actor.id) {
      throw new ForbiddenException({
        code: 'SECOND_PERSON_REQUIRED',
        message: 'A request must be approved by someone other than its author',
      });
    }
    await this.assertHolds(actor, request.permission);

    // Claimed before it is carried out, on the status that was read: two
    // approvers pressing at once must not run the action twice.
    const claimed = await this.prisma.adminApprovalRequest.updateMany({
      where: { id, status: ApprovalStatus.PENDING },
      data: {
        status: ApprovalStatus.APPROVED,
        decidedBy: actor.id,
        decidedAt: new Date(),
        decisionNote: note?.trim() || null,
      },
    });
    if (claimed.count === 0) {
      throw new ConflictException({
        code: 'APPROVAL_ALREADY_DECIDED',
        message: 'This request has already been decided',
      });
    }

    try {
      await this.carryOut(actor, request);
    } catch (error) {
      // The world moved since it was asked for — the account was deleted, the
      // entry joined a payout. Put the request back so the refusal is the
      // approver's to read and act on, not a silent "approved".
      await this.prisma.adminApprovalRequest.updateMany({
        where: { id, status: ApprovalStatus.APPROVED },
        data: {
          status: ApprovalStatus.PENDING,
          decidedBy: null,
          decidedAt: null,
          decisionNote: null,
        },
      });
      throw error;
    }

    await this.audit.record({
      actorId: actor.id,
      action: 'approval_granted',
      category: 'admin',
      outcome: 'success',
      severity: AuditSeverity.WARNING,
      metadata: {
        request_id: id,
        requested_action: request.action,
        requested_by: request.requestedBy,
        target_id: request.targetId,
      },
    });
    return this.detail(id);
  }

  /** Refused by a second person, or withdrawn by whoever asked. */
  async reject(actor: AuthUser, id: string, note?: string) {
    const request = await this.pending(id);
    const own = request.requestedBy === actor.id;
    if (!own) await this.assertHolds(actor, request.permission);

    const closed = await this.prisma.adminApprovalRequest.updateMany({
      where: { id, status: ApprovalStatus.PENDING },
      data: {
        status: own ? ApprovalStatus.CANCELLED : ApprovalStatus.REJECTED,
        decidedBy: actor.id,
        decidedAt: new Date(),
        decisionNote: note?.trim() || null,
      },
    });
    if (closed.count === 0) {
      throw new ConflictException({
        code: 'APPROVAL_ALREADY_DECIDED',
        message: 'This request has already been decided',
      });
    }
    await this.audit.record({
      actorId: actor.id,
      action: own ? 'approval_withdrawn' : 'approval_refused',
      category: 'admin',
      outcome: 'success',
      severity: AuditSeverity.INFO,
      metadata: {
        request_id: id,
        requested_action: request.action,
        requested_by: request.requestedBy,
      },
    });
    return this.detail(id);
  }

  // ── Internals ─────────────────────────────────────────────────────────────

  private async pending(id: string) {
    const request = await this.prisma.adminApprovalRequest.findUnique({
      where: { id },
    });
    if (!request) throw new NotFoundException('Approval request not found');
    if (request.status !== ApprovalStatus.PENDING) {
      throw new ConflictException({
        code: 'APPROVAL_ALREADY_DECIDED',
        message: 'This request has already been decided',
      });
    }
    if (request.expiresAt.getTime() <= Date.now()) {
      await this.prisma.adminApprovalRequest.updateMany({
        where: { id, status: ApprovalStatus.PENDING },
        data: { status: ApprovalStatus.EXPIRED },
      });
      throw new ConflictException({
        code: 'APPROVAL_EXPIRED',
        message: 'This request has expired — ask again',
      });
    }
    return request;
  }

  /** Approving is not a way to borrow a permission. */
  private async assertHolds(actor: AuthUser, permission: string) {
    if (actor.role === UserRole.SUPER_ADMIN) return;
    const held = await resolvePermissions(this.prisma, actor.id, actor.role);
    if (!held.has(permission) && !held.has('*')) {
      throw new ForbiddenException({
        code: 'APPROVER_LACKS_PERMISSION',
        message: 'You cannot approve an action you may not take yourself',
      });
    }
  }

  /**
   * Run what was asked for, as the approver.
   *
   * Through the same service methods a direct action uses, so every check
   * runs again against today's data and against the *approver* — her rank
   * must clear the role being granted exactly as the requester's had to.
   */
  private async carryOut(
    actor: AuthUser,
    request: { action: string; targetId: string | null; payload: Prisma.JsonValue },
  ) {
    const payload = request.payload as Record<string, unknown>;
    switch (request.action) {
      case ApprovalAction.grantRole:
        await this.admin.updateUser(
          actor.id,
          request.targetId as string,
          payload as unknown as UpdateUserAdminDto,
        );
        return;
      case ApprovalAction.markCommissionPaid:
        await this.admin.updateCommissionLedger(
          actor.id,
          request.targetId as string,
          payload as unknown as UpdateCommissionLedgerDto,
        );
        return;
      case ApprovalAction.changeSensitiveSetting: {
        const { restored_from: restoredFrom, ...setting } = payload as {
          restored_from?: string;
        } & Record<string, unknown>;
        await this.admin.upsertSystemSetting(
          actor.id,
          setting as unknown as UpsertSystemSettingDto,
          restoredFrom,
        );
        return;
      }
      default:
        throw new BadRequestException('Unknown approval action');
    }
  }

  private async detail(id: string) {
    const request = await this.prisma.adminApprovalRequest.findUniqueOrThrow({
      where: { id },
      include: {
        requester: { select: { name: true } },
        decider: { select: { name: true } },
      },
    });
    return this.serialize(request);
  }

  /** The payload is deliberately absent: for a setting, it is the secret. */
  private serialize(request: {
    id: string;
    action: string;
    targetId: string | null;
    summary: string;
    reason: string | null;
    status: ApprovalStatus;
    requestedBy: string;
    decidedBy: string | null;
    decisionNote: string | null;
    decidedAt: Date | null;
    expiresAt: Date;
    createdAt: Date;
    requester?: { name: string } | null;
    decider?: { name: string } | null;
  }) {
    return {
      id: request.id,
      action: request.action,
      target_id: request.targetId,
      summary: request.summary,
      reason: request.reason,
      status: request.status,
      requested_by: request.requestedBy,
      requester_name: request.requester?.name ?? null,
      decided_by: request.decidedBy,
      decider_name: request.decider?.name ?? null,
      decision_note: request.decisionNote,
      decided_at: request.decidedAt?.toISOString() ?? null,
      expires_at: request.expiresAt.toISOString(),
      created_at: request.createdAt.toISOString(),
    };
  }
}
