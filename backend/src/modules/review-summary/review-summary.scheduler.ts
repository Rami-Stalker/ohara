import { Injectable, Logger } from '@nestjs/common';
import { ScheduledJob } from '../../common/scheduling/scheduled-job.decorator';
import { ReviewSummaryService } from './review-summary.service';

/** Nightly: model phrasing for review summaries, when a model is configured. */
@Injectable()
export class ReviewSummaryScheduler {
  private readonly logger = new Logger(ReviewSummaryScheduler.name);

  constructor(private readonly summaries: ReviewSummaryService) {}

  @ScheduledJob({ cron: '0 40 3 * * *', staleAfterMinutes: 1440 })
  async rephrase(): Promise<void> {
    const done = await this.summaries.rephraseStale();
    if (done > 0) this.logger.log(`Review summaries: ${done} rephrased`);
  }
}
