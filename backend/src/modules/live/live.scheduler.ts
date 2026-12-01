import { Injectable, Logger } from '@nestjs/common';
import { ScheduledJob } from '../../common/scheduling/scheduled-job.decorator';
import { LiveService } from './live.service';

/** Ends forgotten streams and cancels ones that never started. */
@Injectable()
export class LiveScheduler {
  private readonly logger = new Logger(LiveScheduler.name);

  constructor(private readonly live: LiveService) {}

  @ScheduledJob({ cron: '0 */10 * * * *', staleAfterMinutes: 60 })
  async sweep(): Promise<void> {
    const { ended, cancelled } = await this.live.sweep();
    if (ended + cancelled > 0) {
      this.logger.log(`Live sweep: ${ended} ended, ${cancelled} cancelled`);
    }
  }
}
