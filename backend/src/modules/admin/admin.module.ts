import { Module } from '@nestjs/common';
import { CodTrustModule } from '../cod-trust/cod-trust.module';
import { AuthModule } from '../auth/auth.module';
import { SupportModule } from '../support/support.module';
import { CommerceContentModule } from '../commerce-content/commerce-content.module';
import { NotificationsModule } from '../notifications/notifications.module';
import { ModerationDecisionService } from './moderation-decision.service';
import { ApprovalsService } from './approvals.service';
import { AdminController } from './admin.controller';
import { AdminService } from './admin.service';

@Module({
  imports: [
    AuthModule,
    CodTrustModule,
    SupportModule,
    CommerceContentModule,
    NotificationsModule,
  ],
  controllers: [AdminController],
  providers: [AdminService, ModerationDecisionService, ApprovalsService],
})
export class AdminModule {}
