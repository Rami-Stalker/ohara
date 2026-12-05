import { Module } from '@nestjs/common';
import { NotificationsModule } from '../notifications/notifications.module';
import { TeamBuysController } from './team-buys.controller';
import { TeamBuysScheduler } from './team-buys.scheduler';
import { TeamBuysService } from './team-buys.service';

/**
 * «اشتري مع صديقاتك». Below orders: checkout reads unlocked team prices
 * from here; nothing here reaches back into orders.
 */
@Module({
  imports: [NotificationsModule],
  controllers: [TeamBuysController],
  providers: [TeamBuysService, TeamBuysScheduler],
  exports: [TeamBuysService],
})
export class TeamBuysModule {}
