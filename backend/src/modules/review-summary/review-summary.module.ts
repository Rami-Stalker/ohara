import { Module } from '@nestjs/common';
import { ReviewSummaryController } from './review-summary.controller';
import { ReviewSummaryScheduler } from './review-summary.scheduler';
import { ReviewSummaryService } from './review-summary.service';

/** «ملخص المراجعات». */
@Module({
  controllers: [ReviewSummaryController],
  providers: [ReviewSummaryService, ReviewSummaryScheduler],
})
export class ReviewSummaryModule {}
