import {
  Body,
  Controller,
  Get,
  HttpCode,
  HttpStatus,
  Param,
  ParseUUIDPipe,
  Post,
  Put,
} from '@nestjs/common';
import { Type } from 'class-transformer';
import { IsIn, IsNumber, IsOptional, Min, ValidateIf } from 'class-validator';
import { CurrentUser } from '../../common/decorators/current-user.decorator';
import { OptionalAuth } from '../../common/decorators/optional-auth.decorator';
import { SelfScoped } from '../../common/decorators/self-scoped.decorator';
import { TEAM_SIZES } from './team-buy';
import { TeamBuysService } from './team-buys.service';

class TeamTermsDto {
  /** Null turns the team price off. */
  @ValidateIf((dto: TeamTermsDto) => dto.team_price !== null)
  @Type(() => Number)
  @IsNumber({ maxDecimalPlaces: 4 })
  @Min(0)
  team_price!: number | null;

  @IsOptional()
  @IsIn([...TEAM_SIZES])
  team_size?: number;
}

/**
 * «اشتري مع صديقاتك». Reading a team is open — the link is shared with people
 * who may not have signed in yet; joining is not.
 */
@SelfScoped('a team is reached by its share code; terms are set only on the seller’s own offer')
@Controller('')
export class TeamBuysController {
  constructor(private readonly teams: TeamBuysService) {}

  @OptionalAuth()
  @Get('products/:id/teams')
  forProduct(
    @Param('id', ParseUUIDPipe) productId: string,
    @CurrentUser('id') viewerId?: string,
  ) {
    return this.teams.forProduct(productId, viewerId);
  }

  @Get('teams/mine')
  mine(@CurrentUser('id') userId: string) {
    return this.teams.mine(userId);
  }

  @OptionalAuth()
  @Get('teams/:code')
  byCode(@Param('code') code: string, @CurrentUser('id') viewerId?: string) {
    return this.teams.byCode(code, viewerId);
  }

  @Post('offers/:id/teams')
  start(
    @CurrentUser('id') userId: string,
    @Param('id', ParseUUIDPipe) offerId: string,
  ) {
    return this.teams.start(userId, offerId);
  }

  @Post('teams/:code/join')
  @HttpCode(HttpStatus.OK)
  join(@CurrentUser('id') userId: string, @Param('code') code: string) {
    return this.teams.join(userId, code);
  }

  @Put('seller/offers/:id/team')
  @HttpCode(HttpStatus.OK)
  setTerms(
    @CurrentUser('id') sellerId: string,
    @Param('id', ParseUUIDPipe) offerId: string,
    @Body() dto: TeamTermsDto,
  ) {
    return this.teams.setTerms(sellerId, offerId, dto);
  }
}
