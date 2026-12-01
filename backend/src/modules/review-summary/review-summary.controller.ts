import { Controller, Get, Param, ParseUUIDPipe } from '@nestjs/common';
import { Public } from '../../common/decorators/public.decorator';
import { ReviewSummaryService } from './review-summary.service';

@Controller('')
export class ReviewSummaryController {
  constructor(private readonly summaries: ReviewSummaryService) {}

  /** Public catalogue data — null until a product has three approved reviews. */
  @Public()
  @Get('products/:id/review-summary')
  async summary(@Param('id', ParseUUIDPipe) productId: string) {
    return { summary: await this.summaries.forProduct(productId) };
  }
}
