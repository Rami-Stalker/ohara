import { Injectable, Logger } from '@nestjs/common';
import { ScheduledJob } from '../../common/scheduling/scheduled-job.decorator';
import { StoryStickersService } from './story-stickers.service';

/** «ذكّريني» on a countdown sticker, once it ends. */
@Injectable()
export class StoriesScheduler {
  private readonly logger = new Logger(StoriesScheduler.name);

  constructor(private readonly stickers: StoryStickersService) {}

  @ScheduledJob({ cron: '0 */5 * * * *', staleAfterMinutes: 30 })
  async countdownReminders(): Promise<void> {
    const sent = await this.stickers.sendDueCountdownReminders();
    if (sent > 0) this.logger.log(`Sent ${sent} countdown reminder(s)`);
  }
}
