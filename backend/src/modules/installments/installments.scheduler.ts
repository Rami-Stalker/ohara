import { Injectable, Logger } from '@nestjs/common';
import { ScheduledJob } from '../../common/scheduling/scheduled-job.decorator';
import { InstallmentsService } from './installments.service';

/**
 * «قسّطيها», while nobody is looking: reminders, defaults, and tidying plans
 * whose order never went ahead. Hourly is plenty — the marks are days apart
 * and each is claimed once.
 */
@Injectable()
export class InstallmentsScheduler {
  private readonly logger = new Logger(InstallmentsScheduler.name);

  constructor(private readonly installments: InstallmentsService) {}

  @ScheduledJob({ cron: '0 23 * * * *', staleAfterMinutes: 180, catchUp: true })
  async sweep(): Promise<void> {
    const result = await this.installments.sweep();
    if (result.cancelled + result.reminded + result.defaulted > 0) {
      this.logger.log(
        `Instalments: ${result.reminded} reminded, ${result.defaulted} defaulted, ${result.cancelled} cancelled`,
      );
    }
  }
}
