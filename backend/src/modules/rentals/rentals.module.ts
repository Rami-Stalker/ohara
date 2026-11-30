import { Module } from '@nestjs/common';
import { MediaModule } from '../media/media.module';
import { NotificationsModule } from '../notifications/notifications.module';
import { PricingModule } from '../pricing/pricing.module';
import { RentalAvailabilityService } from './rental-availability.service';
import { RentalBookingsService } from './rental-bookings.service';
import { RentalShopsService } from './rental-shops.service';
import { RentalBookingsController, RentalsController } from './rentals.controller';
import { RentalsScheduler } from './rentals.scheduler';

/**
 * «تأجير الفساتين والأزياء» — rental shops, their wardrobes, and rentals.
 *
 * Built like `SalonsModule`, on what exists: a SELLER account owns the shop,
 * the chat that exists carries the conversation, the notification service
 * carries the reminders, the address book carries a delivery, `MediaModule`
 * holds the photographs, and `ExchangeRateService` normalises prices so one
 * directory can sort a mixed-currency wardrobe.
 *
 * What is new is a calendar of *days* rather than hours, and its invariant: a
 * piece is never lent twice for the same day. See `RentalBookingsService`.
 */
@Module({
  imports: [PricingModule, NotificationsModule, MediaModule],
  controllers: [RentalsController, RentalBookingsController],
  providers: [
    RentalShopsService,
    RentalAvailabilityService,
    RentalBookingsService,
    RentalsScheduler,
  ],
  exports: [RentalShopsService, RentalBookingsService, RentalAvailabilityService],
})
export class RentalsModule {}
