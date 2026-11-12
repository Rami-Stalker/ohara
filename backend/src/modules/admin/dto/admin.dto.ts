import { Transform } from 'class-transformer';
import {
  Allow,
  IsBoolean,
  IsIn,
  IsEnum,
  IsISO8601,
  IsInt,
  IsOptional,
  IsString,
  IsUUID,
  Max,
  MaxLength,
  Min,
  MinLength,
} from 'class-validator';
import {
  CommissionStatus,
  ModerationStatus,
  ProductStatus,
  ReportStatus,
  SupportPriority,
  SupportTicketStatus,
  UserRole,
} from '@prisma/client';

export class AdminListQueryDto {
  @IsOptional()
  @Transform(({ value }) => Number(value))
  @IsInt()
  @Min(1)
  page = 1;

  @IsOptional()
  @Transform(({ value }) => Number(value))
  @IsInt()
  @Min(1)
  @Max(100)
  limit = 25;

  @IsOptional()
  @IsString()
  @MaxLength(120)
  q?: string;

  /**
   * Queue filter, validated per endpoint rather than here.
   *
   * Each list this serves has its own status enum — a moderation case, a
   * support ticket and a seller application do not share one — so the DTO
   * carries the raw token and the service casts it into the filter its own
   * table understands. Prisma rejects a value that is not in the enum, which
   * is the check that matters.
   */
  @IsOptional()
  @Transform(({ value }) =>
    typeof value === 'string' ? value.toUpperCase() : value,
  )
  @IsString()
  @MaxLength(40)
  status?: string;
}

/** Why a staff member did it. Ends up in the audit entry, not on the record. */
class AdminReasonDto {
  @IsOptional()
  @IsString()
  @MaxLength(500)
  reason?: string;
}

export class UpdateUserAdminDto extends AdminReasonDto {
  @IsOptional()
  @Transform(({ value }) =>
    typeof value === 'string' ? value.toUpperCase() : value,
  )
  @IsEnum(UserRole)
  role?: UserRole;

  @IsOptional()
  @IsBoolean()
  disabled?: boolean;

  /**
   * With `disabled: true`, how many days until the suspension lifts on its
   * own. Absent, it lasts until somebody restores the account.
   */
  @IsOptional()
  @Transform(({ value }) =>
    value === '' || value === null || value === undefined ? undefined : Number(value),
  )
  @IsInt()
  @Min(1)
  @Max(365)
  disabled_for_days?: number;
}

export class UpdateProductAdminDto extends AdminReasonDto {
  @IsOptional()
  @Transform(({ value }) =>
    typeof value === 'string' ? value.toUpperCase() : value,
  )
  @IsEnum(ProductStatus)
  status?: ProductStatus;

  /** Homepage curation (Q70). Belongs to the product, not to a seller's offer. */
  @IsOptional()
  @IsBoolean()
  is_featured?: boolean;

  @IsOptional()
  @IsBoolean()
  show_in_feed?: boolean;
}

export class UpdateSupportTicketDto {
  @IsOptional()
  @IsEnum(SupportTicketStatus)
  status?: SupportTicketStatus;

  @IsOptional()
  @IsEnum(SupportPriority)
  priority?: SupportPriority;

  /**
   * An answer to the customer, written from the console. Posted as a support
   * message — the same one the customer's app shows and is notified about —
   * before any status change in the same request is applied.
   */
  @IsOptional()
  @IsString()
  @MaxLength(2000)
  reply?: string;

  /**
   * `true` takes the ticket — «استلمتُها» — and `false` puts it back on the
   * line. Without an owner every new message rings the whole front line and
   * two agents can answer the same customer.
   */
  @IsOptional()
  @IsBoolean()
  claim?: boolean;
}

export class UpdateModerationCaseDto {
  @IsEnum(ModerationStatus)
  status!: ModerationStatus;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  resolution?: string;
}

export class CreateCommissionRuleDto {
  @IsString()
  @MaxLength(120)
  name!: string;

  @Transform(({ value }) => Number(value))
  @IsInt()
  @Min(0)
  @Max(5000)
  rate_bps!: number;

  @IsOptional()
  @IsString()
  @MaxLength(80)
  category?: string;

  @IsOptional()
  @IsString()
  @MaxLength(80)
  seller_tier?: string;
}

export class UpdateCommissionLedgerDto {
  @IsEnum(CommissionStatus)
  status!: CommissionStatus;
}

export class UpdateReportDto {
  @IsEnum(ReportStatus)
  status!: ReportStatus;
}

export class UpsertSystemSettingDto {
  @IsString()
  @MaxLength(120)
  key!: string;

  /**
   * A setting's value is arbitrary JSON — a flag, a rate, a nested object —
   * so there is nothing to validate its shape against.
   *
   * `@Allow()` is not decoration: the global pipe runs `whitelist` with
   * `forbidNonWhitelisted`, so a property carrying no class-validator
   * decorator at all is not merely stripped, it is *rejected*. Without this
   * the route answered every well-formed request with
   * `400 property value should not exist`, which is why the console could
   * never write a setting.
   */
  @Allow()
  value!: unknown;

  @IsOptional()
  @IsBoolean()
  sensitive?: boolean;
}

/** A second person's answer to a request, with an optional word on why. */
export class DecideApprovalDto {
  @IsOptional()
  @IsString()
  @MaxLength(500)
  note?: string;
}

/**
 * Support calling off an order. `on_behalf` says whose decision it was —
 * the customer asked, or the boutique cannot fulfil it — because the two land
 * on different statuses and count against different people's records.
 */
export class AdminCancelOrderDto {
  @IsString()
  @MinLength(10)
  @MaxLength(500)
  reason!: string;

  @IsIn(['customer', 'seller'])
  on_behalf!: 'customer' | 'seller';
}

/**
 * The audit trail's filters. `status` (inherited) is the severity — INFO,
 * WARNING, CRITICAL — because that is the one queue filter this list has.
 */
export class AdminAuditQueryDto extends AdminListQueryDto {
  @IsOptional()
  @IsISO8601()
  from?: string;

  @IsOptional()
  @IsISO8601()
  to?: string;

  @IsOptional()
  @IsString()
  @MaxLength(40)
  category?: string;

  @IsOptional()
  @IsUUID()
  actor_id?: string;

  /** Everything that happened to one record — an order, an account. */
  @IsOptional()
  @IsString()
  @MaxLength(80)
  target_id?: string;
}

export class RollbackSystemSettingDto {
  @IsUUID()
  version_id!: string;
}
