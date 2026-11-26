import {
  Body,
  Controller,
  Delete,
  Get,
  HttpCode,
  HttpStatus,
  Param,
  ParseUUIDPipe,
  Put,
  Query,
} from '@nestjs/common';
import { Type } from 'class-transformer';
import { IsInt, IsNumber, IsOptional, Max, Min } from 'class-validator';
import { CurrentUser } from '../../common/decorators/current-user.decorator';
import { OptionalAuth } from '../../common/decorators/optional-auth.decorator';
import { SelfScoped } from '../../common/decorators/self-scoped.decorator';
import { PriceWatchService } from './price-watch.service';

class PriceHistoryQuery {
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(7)
  @Max(180)
  days?: number;
}

class SetPriceAlertDto {
  /** In SYP — every figure on the history is. */
  @Type(() => Number)
  @IsNumber({ maxDecimalPlaces: 0 })
  @Min(1)
  target_price!: number;
}

/**
 * `/products/:id/price-history` is public — the chart is part of the product
 * page. `/price-alerts` belongs to her alone.
 */
@SelfScoped('alerts are keyed by the caller; price history is public catalogue data')
@Controller('')
export class PriceWatchController {
  constructor(private readonly prices: PriceWatchService) {}

  @OptionalAuth()
  @Get('products/:id/price-history')
  history(
    @Param('id', ParseUUIDPipe) productId: string,
    @Query() query: PriceHistoryQuery,
  ) {
    return this.prices.history(productId, query.days ?? 30);
  }

  @Get('price-alerts')
  list(@CurrentUser('id') userId: string) {
    return this.prices.listAlerts(userId);
  }

  @Put('price-alerts/:productId')
  @HttpCode(HttpStatus.OK)
  set(
    @CurrentUser('id') userId: string,
    @Param('productId', ParseUUIDPipe) productId: string,
    @Body() dto: SetPriceAlertDto,
  ) {
    return this.prices.setAlert(userId, productId, dto.target_price);
  }

  @Delete('price-alerts/:productId')
  @HttpCode(HttpStatus.OK)
  remove(
    @CurrentUser('id') userId: string,
    @Param('productId', ParseUUIDPipe) productId: string,
  ) {
    return this.prices.removeAlert(userId, productId);
  }
}
