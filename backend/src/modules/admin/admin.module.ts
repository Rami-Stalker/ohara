import { Module } from '@nestjs/common';
import { CodTrustModule } from '../cod-trust/cod-trust.module';
import { AuthModule } from '../auth/auth.module';
import { SupportModule } from '../support/support.module';
import { CommerceContentModule } from '../commerce-content/commerce-content.module';
import { NotificationsModule } from '../notifications/notifications.module';
import { ModerationDecisionService } from './moderation-decision.service';
import { ApprovalsService } from './approvals.service';
import { OrderInterventionService } from './order-intervention.service';
import { AdminSearchService } from './admin-search.service';
import { AdminScheduler } from './admin.scheduler';
import { FinanceModule } from '../finance/finance.module';
import { OrderWorkflowModule } from '../orders/workflow/order-workflow.module';
import { AdminController } from './admin.controller';
import { AdminService } from './admin.service';

@Module({
  imports: [
    AuthModule,
    CodTrustModule,
    SupportModule,
    CommerceContentModule,
    NotificationsModule,
    FinanceModule,
    OrderWorkflowModule,
  ],
  controllers: [AdminController],
  providers: [
    AdminService,
    ModerationDecisionService,
    ApprovalsService,
    OrderInterventionService,
    AdminSearchService,
    AdminScheduler,
  ],
})
export class AdminModule {}
