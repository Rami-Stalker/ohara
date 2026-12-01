import {
  Body,
  Controller,
  Delete,
  Get,
  HttpCode,
  HttpStatus,
  Param,
  ParseUUIDPipe,
  Post,
  Query,
} from '@nestjs/common';
import { Throttle } from '@nestjs/throttler';
import { UserRole } from '@prisma/client';
import {
  ArrayMaxSize,
  ArrayMinSize,
  IsArray,
  IsDateString,
  IsInt,
  IsOptional,
  IsString,
  IsUUID,
  IsUrl,
  Max,
  MaxLength,
  Min,
} from 'class-validator';
import { CurrentUser } from '../../common/decorators/current-user.decorator';
import { OptionalAuth } from '../../common/decorators/optional-auth.decorator';
import { Roles } from '../../common/decorators/roles.decorator';
import { SelfScoped } from '../../common/decorators/self-scoped.decorator';
import { LIVE_DISCOUNT_RANGE, LiveService, MAX_LIVE_PRODUCTS } from './live.service';

class CreateLiveDto {
  @IsString()
  @MaxLength(80)
  title!: string;

  @IsOptional()
  @IsUrl({ require_tld: false })
  cover_url?: string;

  @IsOptional()
  @IsDateString()
  scheduled_at?: string;

  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(MAX_LIVE_PRODUCTS)
  @IsUUID('all', { each: true })
  offer_ids!: string[];

  @IsOptional()
  @IsInt()
  @Min(LIVE_DISCOUNT_RANGE.min)
  @Max(LIVE_DISCOUNT_RANGE.max)
  live_discount_percent?: number;
}

class PinDto {
  @IsUUID()
  offer_id!: string;
}

class CommentDto {
  @IsString()
  @MaxLength(200)
  text!: string;
}

class CommentsQuery {
  @IsOptional()
  @IsDateString()
  after?: string;
}

/**
 * «بث مباشر». Watching and reading comments is public; commenting and
 * reminders need an account; running a stream needs to be a boutique, and
 * ownership of the stream is checked in the service.
 */
@SelfScoped('streams are public; seller actions are checked against the stream owner')
@Controller('live')
export class LiveController {
  constructor(private readonly live: LiveService) {}

  @OptionalAuth()
  @Get()
  feed(@CurrentUser('id') viewerId?: string) {
    return this.live.feed(viewerId);
  }

  @Roles(UserRole.SELLER)
  @Get('mine')
  mine(@CurrentUser('id') sellerId: string) {
    return this.live.mine(sellerId);
  }

  @OptionalAuth()
  @Get(':id')
  detail(@Param('id', ParseUUIDPipe) id: string, @CurrentUser('id') viewerId?: string) {
    return this.live.detail(id, viewerId);
  }

  @Roles(UserRole.SELLER)
  @Throttle({ default: { limit: 10, ttl: 3_600_000 } })
  @Post()
  create(@CurrentUser('id') sellerId: string, @Body() dto: CreateLiveDto) {
    return this.live.create(sellerId, dto);
  }

  @Roles(UserRole.SELLER)
  @Post(':id/start')
  @HttpCode(HttpStatus.OK)
  start(@CurrentUser('id') sellerId: string, @Param('id', ParseUUIDPipe) id: string) {
    return this.live.start(sellerId, id);
  }

  @Roles(UserRole.SELLER)
  @Post(':id/end')
  @HttpCode(HttpStatus.OK)
  end(@CurrentUser('id') sellerId: string, @Param('id', ParseUUIDPipe) id: string) {
    return this.live.end(sellerId, id);
  }

  @Roles(UserRole.SELLER)
  @Post(':id/pin')
  @HttpCode(HttpStatus.OK)
  pin(
    @CurrentUser('id') sellerId: string,
    @Param('id', ParseUUIDPipe) id: string,
    @Body() dto: PinDto,
  ) {
    return this.live.pin(sellerId, id, dto.offer_id);
  }

  @OptionalAuth()
  @Throttle({ default: { limit: 30, ttl: 60_000 } })
  @Post(':id/watch')
  @HttpCode(HttpStatus.OK)
  watch(
    @Param('id', ParseUUIDPipe) id: string,
    @CurrentUser() viewer?: { id: string; name?: string },
  ) {
    return this.live.watch(id, { id: viewer?.id, name: viewer?.name });
  }

  @OptionalAuth()
  @Get(':id/comments')
  comments(@Param('id', ParseUUIDPipe) id: string, @Query() query: CommentsQuery) {
    return this.live.comments(id, query.after);
  }

  @Throttle({ default: { limit: 12, ttl: 60_000 } })
  @Post(':id/comments')
  comment(
    @CurrentUser('id') userId: string,
    @Param('id', ParseUUIDPipe) id: string,
    @Body() dto: CommentDto,
  ) {
    return this.live.comment(userId, id, dto.text);
  }

  @Roles(UserRole.SELLER)
  @Delete(':id/comments/:commentId')
  @HttpCode(HttpStatus.OK)
  hideComment(
    @CurrentUser('id') sellerId: string,
    @Param('id', ParseUUIDPipe) id: string,
    @Param('commentId', ParseUUIDPipe) commentId: string,
  ) {
    return this.live.hideComment(sellerId, id, commentId);
  }

  @Roles(UserRole.SUPER_ADMIN, UserRole.ADMIN, UserRole.CONTENT_MODERATOR)
  @Delete('admin/comments/:commentId')
  @HttpCode(HttpStatus.OK)
  moderate(@Param('commentId', ParseUUIDPipe) commentId: string) {
    return this.live.moderateComment(commentId);
  }

  @Post(':id/remind')
  @HttpCode(HttpStatus.OK)
  remind(@CurrentUser('id') userId: string, @Param('id', ParseUUIDPipe) id: string) {
    return this.live.toggleReminder(userId, id);
  }
}
