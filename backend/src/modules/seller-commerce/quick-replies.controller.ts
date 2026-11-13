import {
  Body,
  Controller,
  Delete,
  Get,
  HttpCode,
  HttpStatus,
  Param,
  ParseUUIDPipe,
  Patch,
  Post,
} from '@nestjs/common';
import { IsOptional, IsString, MaxLength, MinLength } from 'class-validator';
import { UserRole } from '@prisma/client';
import { CurrentUser } from '../../common/decorators/current-user.decorator';
import { Roles } from '../../common/decorators/roles.decorator';
import {
  QUICK_REPLY_LIMIT,
  QuickRepliesService,
  serializeQuickReply,
} from './quick-replies.service';

class CreateQuickReplyDto {
  @IsString()
  @MinLength(1)
  @MaxLength(40)
  title!: string;

  @IsString()
  @MinLength(1)
  @MaxLength(1000)
  body!: string;
}

class UpdateQuickReplyDto {
  @IsOptional()
  @IsString()
  @MinLength(1)
  @MaxLength(40)
  title?: string;

  @IsOptional()
  @IsString()
  @MinLength(1)
  @MaxLength(1000)
  body?: string;
}

/**
 * A shop's ready replies for its chats. Reachable by the owner and, through
 * the store header, by a team member who answers the shop's chats.
 */
@Roles(UserRole.SELLER)
@Controller('seller/quick-replies')
export class QuickRepliesController {
  constructor(private readonly replies: QuickRepliesService) {}

  @Get()
  async list(@CurrentUser('id') sellerId: string) {
    const rows = await this.replies.list(sellerId);
    return { limit: QUICK_REPLY_LIMIT, replies: rows.map(serializeQuickReply) };
  }

  @Post()
  async create(
    @CurrentUser('id') sellerId: string,
    @Body() dto: CreateQuickReplyDto,
  ) {
    return serializeQuickReply(await this.replies.create(sellerId, dto));
  }

  @Patch(':id')
  async update(
    @CurrentUser('id') sellerId: string,
    @Param('id', ParseUUIDPipe) id: string,
    @Body() dto: UpdateQuickReplyDto,
  ) {
    return serializeQuickReply(await this.replies.update(sellerId, id, dto));
  }

  @Delete(':id')
  @HttpCode(HttpStatus.NO_CONTENT)
  async remove(
    @CurrentUser('id') sellerId: string,
    @Param('id', ParseUUIDPipe) id: string,
  ) {
    await this.replies.remove(sellerId, id);
  }

  @Post(':id/used')
  @HttpCode(HttpStatus.OK)
  async used(
    @CurrentUser('id') sellerId: string,
    @Param('id', ParseUUIDPipe) id: string,
  ) {
    await this.replies.markUsed(sellerId, id);
    return { used: true };
  }
}
