import { Injectable, Logger } from '@nestjs/common';
import { ScheduledJob } from '../../common/scheduling/scheduled-job.decorator';
import { PriceWatchService } from './price-watch.service';

/** «سجل السعر»: one sample an hour, which also rings alerts. */
@Injectable()
export class PriceWatchScheduler {
  private readonly logger = new Logger(PriceWatchScheduler.name);

  constructor(private readonly prices: PriceWatchService) {}

  @ScheduledJob({ cron: '0 17 * * * *', staleAfterMinutes: 180 })
  async sample(): Promise<void> {
    const written = await this.prices.sampleAll();
    this.logger.log(`Price history: ${written} product(s) sampled`);
  }
}
