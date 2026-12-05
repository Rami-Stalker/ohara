import { Injectable, Logger } from '@nestjs/common';
import { ScheduledJob } from '../../common/scheduling/scheduled-job.decorator';
import { SavedSearchesService } from './saved-searches.service';

/** «بحث محفوظ»: the daily digest of new matches, at most once a day each. */
@Injectable()
export class SavedSearchesScheduler {
  private readonly logger = new Logger(SavedSearchesScheduler.name);

  constructor(private readonly saved: SavedSearchesService) {}

  @ScheduledJob({ cron: '0 33 * * * *', staleAfterMinutes: 180 })
  async digest(): Promise<void> {
    const sent = await this.saved.sendDigests();
    if (sent > 0) this.logger.log(`Saved searches: ${sent} digest(s) sent`);
  }
}
