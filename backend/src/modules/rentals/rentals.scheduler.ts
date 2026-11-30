import { Injectable, Logger } from '@nestjs/common';
import { CronExpression } from '@nestjs/schedule';
import { ScheduledJob } from '../../common/scheduling/scheduled-job.decorator';
import { RentalBookingsService } from './rental-bookings.service';

/**
 * What a rental calendar has to do while nobody is looking. Every job is
 * idempotent against its own state — a claim column or a conditional update —
 * because a sleeping Free instance wakes and runs each overdue job in a
 * catch-up pass, and four runs in a minute must equal one.
 */
@Injectable()
export class RentalsScheduler {
  private readonly logger = new Logger(RentalsScheduler.name);

  constructor(private readonly bookings: RentalBookingsService) {}

  /** Unanswered requests are withdrawn rather than left holding a piece. */
  @ScheduledJob({ cron: CronExpression.EVERY_30_MINUTES, staleAfterMinutes: 180 })
  async expireRequests(): Promise<void> {
    const expired = await this.bookings.expireRequests();
    if (expired > 0) this.logger.log(`Rental requests expired: ${expired}`);
  }

  /** «استلام بكرا» / «الإرجاع بكرا», once each. */
  @ScheduledJob({ cron: CronExpression.EVERY_HOUR, staleAfterMinutes: 240 })
  async remind(): Promise<void> {
    const { pickups, returns } = await this.bookings.sendReminders();
    if (pickups || returns) {
      this.logger.log(`Rental reminders: ${pickups} pickup(s), ${returns} return(s)`);
    }
  }

  /** Late returns, once a day each, and confirmed rentals nobody collected. */
  @ScheduledJob({ cron: CronExpression.EVERY_2_HOURS, staleAfterMinutes: 480 })
  async overdue(): Promise<void> {
    const told = await this.bookings.notifyOverdue();
    const uncollected = await this.bookings.closeUncollected();
    if (told || uncollected) {
      this.logger.log(`Rentals: ${told} overdue notice(s), ${uncollected} uncollected closed`);
    }
  }
}
