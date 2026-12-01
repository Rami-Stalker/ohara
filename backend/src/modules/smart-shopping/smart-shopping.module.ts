import { Module } from '@nestjs/common';
import { NotificationsModule } from '../notifications/notifications.module';
import { SmartShoppingController } from './smart-shopping.controller';
import { SmartShoppingScheduler } from './smart-shopping.scheduler';
import { SmartShoppingService } from './smart-shopping.service';

/** «أكملي الإطلالة» and «خلص عندكِ؟». */
@Module({
  imports: [NotificationsModule],
  controllers: [SmartShoppingController],
  providers: [SmartShoppingService, SmartShoppingScheduler],
})
export class SmartShoppingModule {}
