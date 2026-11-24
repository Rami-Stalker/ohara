import { Injectable, Logger } from '@nestjs/common';
import { CronExpression } from '@nestjs/schedule';
import { ScheduledJob } from '../../common/scheduling/scheduled-job.decorator';
import { ScheduledMessagesService } from './scheduled-messages.service';

/**
 * «جدولة الرسالة»: sends the messages whose time has come.
 *
 * Every minute, because a message scheduled for 9:00 that arrives at 9:10 is
 * a broken promise. Catch-up on start-up for the same reason: an instance that
 * slept through 9:00 sends it as soon as it wakes, not at the next tick.
 */
@Injectable()
export class ScheduledMessagesScheduler {
  private readonly logger = new Logger(ScheduledMessagesScheduler.name);

  constructor(private readonly scheduled: ScheduledMessagesService) {}

  @ScheduledJob({ cron: CronExpression.EVERY_MINUTE, staleAfterMinutes: 10 })
  async dispatchDue(): Promise<void> {
    const { sent, failed } = await this.scheduled.dispatchDue();
    if (sent || failed) {
      this.logger.log(`Scheduled messages: ${sent} sent, ${failed} refused`);
    }
  }
}
