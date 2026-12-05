import { Module } from '@nestjs/common';
import { LedgerModule } from '../ledger/ledger.module';
import { NotificationsModule } from '../notifications/notifications.module';
import { PricingModule } from '../pricing/pricing.module';
import { InstallmentsController } from './installments.controller';
import { InstallmentsScheduler } from './installments.scheduler';
import { InstallmentsService } from './installments.service';

/**
 * «قسّطيها» — buy now, pay over a few months, no interest.
 *
 * Sits underneath orders and finance: checkout creates and activates plans,
 * refunds divert through them. It depends only on the ledger, notifications
 * and exchange rates, so nothing above it is pulled into a cycle.
 * See `InstallmentsService` for how the money is booked.
 */
@Module({
  imports: [LedgerModule, NotificationsModule, PricingModule],
  controllers: [InstallmentsController],
  providers: [InstallmentsService, InstallmentsScheduler],
  exports: [InstallmentsService],
})
export class InstallmentsModule {}
