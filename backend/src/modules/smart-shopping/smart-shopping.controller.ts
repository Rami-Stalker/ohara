import { Controller, Get, Param, ParseUUIDPipe, Query } from '@nestjs/common';
import { Public } from '../../common/decorators/public.decorator';
import { SmartShoppingService } from './smart-shopping.service';

@Controller('')
export class SmartShoppingController {
  constructor(private readonly smart: SmartShoppingService) {}

  /** «أكملي الإطلالة». */
  @Public()
  @Get('products/:id/complete-the-look')
  completeTheLook(
    @Param('id', ParseUUIDPipe) productId: string,
    @Query('limit') limit?: string,
  ) {
    return this.smart.completeTheLook(productId, Number(limit) || 8);
  }
}
