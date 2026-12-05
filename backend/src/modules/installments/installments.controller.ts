import {
  Body,
  Controller,
  Get,
  HttpCode,
  HttpStatus,
  Param,
  ParseUUIDPipe,
  Post,
  Query,
} from '@nestjs/common';
import { UserRole } from '@prisma/client';
import { Money } from '../../common/money';
import { CurrentUser } from '../../common/decorators/current-user.decorator';
import { OptionalAuth } from '../../common/decorators/optional-auth.decorator';
import { Roles } from '../../common/decorators/roles.decorator';
import { SelfScoped } from '../../common/decorators/self-scoped.decorator';
import {
  AdminPlansQueryDto,
  ConfirmInstallmentTransferDto,
  PayInstallmentDto,
  QuoteInstallmentsDto,
  RejectInstallmentTransferDto,
} from './dto/installments.dto';
import {
  serializeInstallmentQuote,
  serializePlan,
} from './installments.serializer';
import { InstallmentsService } from './installments.service';

/**
 * `/installments` — «قسّطيها».
 *
 * The quote is open to a guest so the product page can say «أو قسّطيها»
 * before she signs in; it then tells her to sign in rather than pretending
 * she qualifies. Every plan route is scoped to its owner.
 */
@SelfScoped('every plan and instalment is loaded together with the userId that owns it')
@Controller('installments')
export class InstallmentsController {
  constructor(private readonly installments: InstallmentsService) {}

  @OptionalAuth()
  @Get('quote')
  async quote(
    @Query() dto: QuoteInstallmentsDto,
    @CurrentUser('id') userId?: string,
  ) {
    const quote = await this.installments.quote(
      userId ?? null,
      Money.of(dto.amount, dto.currency),
    );
    return serializeInstallmentQuote(quote);
  }

  // ── Finance — declared before `:id` so the literal path wins ───────────

  @Get('admin/transfers')
  @Roles(UserRole.SUPER_ADMIN, UserRole.FINANCE_ADMIN)
  async pendingTransfers() {
    const rows = await this.installments.pendingTransfers();
    return rows.map((row) => ({
      id: row.id,
      plan_id: row.planId,
      sequence: row.sequence,
      amount: { amount: row.amount.toFixed(4), currency: row.plan.currency },
      method: row.method?.toLowerCase() ?? null,
      reference: row.reference,
      submitted_at: row.submittedAt?.toISOString() ?? null,
      order_number: row.plan.order.number,
      customer_name: row.plan.order.recipientName,
      customer_phone: row.plan.order.recipientPhone,
    }));
  }

  @Post('admin/transfers/:id/confirm')
  @HttpCode(HttpStatus.OK)
  @Roles(UserRole.SUPER_ADMIN, UserRole.FINANCE_ADMIN)
  async confirm(
    @CurrentUser('id') actorId: string,
    @Param('id', ParseUUIDPipe) id: string,
    @Body() dto: ConfirmInstallmentTransferDto,
  ) {
    const row = await this.installments.confirmTransfer(actorId, id, dto.note);
    return { id: row.id, status: row.status.toLowerCase() };
  }

  @Post('admin/transfers/:id/reject')
  @HttpCode(HttpStatus.OK)
  @Roles(UserRole.SUPER_ADMIN, UserRole.FINANCE_ADMIN)
  async reject(
    @CurrentUser('id') actorId: string,
    @Param('id', ParseUUIDPipe) id: string,
    @Body() dto: RejectInstallmentTransferDto,
  ) {
    const row = await this.installments.rejectTransfer(actorId, id, dto.reason);
    return { id: row.id, status: row.status.toLowerCase() };
  }

  @Get('admin/plans')
  @Roles(UserRole.SUPER_ADMIN, UserRole.FINANCE_ADMIN)
  async adminPlans(@Query() dto: AdminPlansQueryDto) {
    const plans = await this.installments.adminPlans(dto.status);
    return plans.map((plan) => ({
      ...serializePlan(plan),
      customer: { id: plan.user.id, name: plan.user.name, phone: plan.user.phone },
    }));
  }

  // ── Hers ────────────────────────────────────────────────────────────────

  @Get()
  async list(@CurrentUser('id') userId: string) {
    const plans = await this.installments.list(userId);
    return plans.map((plan) => serializePlan(plan));
  }

  @Get(':id')
  async detail(
    @CurrentUser('id') userId: string,
    @Param('id', ParseUUIDPipe) id: string,
  ) {
    return serializePlan(await this.installments.detail(userId, id));
  }

  @Post('installment/:id/pay')
  @HttpCode(HttpStatus.OK)
  async pay(
    @CurrentUser('id') userId: string,
    @Param('id', ParseUUIDPipe) id: string,
    @Body() dto: PayInstallmentDto,
  ) {
    return serializePlan(
      await this.installments.pay(userId, id, {
        method: dto.method,
        reference: dto.reference,
      }),
    );
  }
}
