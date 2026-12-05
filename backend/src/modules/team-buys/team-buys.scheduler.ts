import { Injectable, Logger } from '@nestjs/common';
import { ScheduledJob } from '../../common/scheduling/scheduled-job.decorator';
import { TeamBuysService } from './team-buys.service';

/** «اشتري مع صديقاتك»: closes teams that did not fill in time. */
@Injectable()
export class TeamBuysScheduler {
  private readonly logger = new Logger(TeamBuysScheduler.name);

  constructor(private readonly teams: TeamBuysService) {}

  @ScheduledJob({ cron: '0 */10 * * * *', staleAfterMinutes: 60 })
  async expire(): Promise<void> {
    const expired = await this.teams.expireStale();
    if (expired > 0) this.logger.log(`Teams: ${expired} expired`);
  }
}
