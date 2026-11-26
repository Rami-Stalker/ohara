import { Module } from '@nestjs/common';
import { NotificationsModule } from '../notifications/notifications.module';
import { PricingModule } from '../pricing/pricing.module';
import { PriceWatchController } from './price-watch.controller';
import { PriceWatchScheduler } from './price-watch.scheduler';
import { PriceWatchService } from './price-watch.service';

/**
 * «سجل السعر» and «نبّهيني إذا نزل السعر». Depends on nothing above the
 * catalogue, so `ProductsModule` can import it to ring alerts the moment a
 * seller lowers a price.
 */
@Module({
  imports: [NotificationsModule, PricingModule],
  controllers: [PriceWatchController],
  providers: [PriceWatchService, PriceWatchScheduler],
  exports: [PriceWatchService],
})
export class PriceWatchModule {}
