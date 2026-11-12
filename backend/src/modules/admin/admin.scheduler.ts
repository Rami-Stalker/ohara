import { Injectable, Logger } from '@nestjs/common';
import { ScheduledJob } from '../../common/scheduling/scheduled-job.decorator';
import { AdminService } from './admin.service';

/**
 * What the console has to do while nobody is looking at it.
 *
 * A timed suspension lifts here. Every five minutes, so «يوم واحد» ends
 * within five minutes of a day, and idempotent: each lift is a conditional
 * write against the end date it read, so a catch-up pass that finds the same
 * account a second time changes nothing.
 */
@Injectable()
export class AdminScheduler {
  private readonly logger = new Logger(AdminScheduler.name);

  constructor(private readonly admin: AdminService) {}

  @ScheduledJob({ cron: '0 */5 * * * *', staleAfterMinutes: 60 })
  async liftSuspensions(): Promise<void> {
    const lifted = await this.admin.liftExpiredSuspensions();
    if (lifted > 0) this.logger.log(`Lifted ${lifted} timed suspension(s)`);
  }
}
