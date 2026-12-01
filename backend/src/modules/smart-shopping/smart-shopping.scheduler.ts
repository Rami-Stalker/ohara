import { Injectable, Logger } from '@nestjs/common';
import { ScheduledJob } from '../../common/scheduling/scheduled-job.decorator';
import { SmartShoppingService } from './smart-shopping.service';

/** «خلص عندكِ؟» — once a day, at a reasonable hour in Damascus (UTC+3). */
@Injectable()
export class SmartShoppingScheduler {
  private readonly logger = new Logger(SmartShoppingScheduler.name);

  constructor(private readonly smart: SmartShoppingService) {}

  @ScheduledJob({ cron: '0 20 8 * * *', staleAfterMinutes: 1440 })
  async replenish(): Promise<void> {
    const sent = await this.smart.sendReplenishReminders();
    if (sent > 0) this.logger.log(`Replenish reminders: ${sent} sent`);
  }
}
