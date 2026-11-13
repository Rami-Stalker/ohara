import { Injectable, Logger } from '@nestjs/common';
import { ScheduledJob } from '../../common/scheduling/scheduled-job.decorator';
import { StockForecastService } from './stock-forecast.service';
import { PrepAlertsService } from './prep-alerts.service';

/** The morning stock forecast, told to each seller who needs it. */
@Injectable()
export class SellerCommerceScheduler {
  private readonly logger = new Logger(SellerCommerceScheduler.name);

  constructor(
    private readonly stock: StockForecastService,
    private readonly prep: PrepAlertsService,
  ) {}

  /** 06:00 UTC is 09:00 in Damascus: before the shop opens, after she wakes. */
  @ScheduledJob({ cron: '0 0 6 * * *', staleAfterMinutes: 1500 })
  async forecastStock(): Promise<void> {
    const told = await this.stock.alertDue();
    if (told > 0) this.logger.log(`Told ${told} seller(s) about running-out stock`);
  }

  /** Hourly: a parcel due today should not wait for tomorrow's digest. */
  @ScheduledJob({ cron: '0 20 * * * *', staleAfterMinutes: 180 })
  async preparationDue(): Promise<void> {
    const told = await this.prep.alertDue();
    if (told > 0) this.logger.log(`Told ${told} seller(s) about parcels due`);
  }
}
