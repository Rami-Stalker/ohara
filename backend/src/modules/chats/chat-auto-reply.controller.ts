import { Body, Controller, Get, Put } from '@nestjs/common';
import { UserRole } from '@prisma/client';
import { CurrentUser } from '../../common/decorators/current-user.decorator';
import { Roles } from '../../common/decorators/roles.decorator';
import { ChatsService } from './chats.service';
import { AutoReplyDto } from './dto/chat.dto';

/**
 * «الرد التلقائي» — a boutique's away message. Its own path rather than
 * `/chats/…`, where `:id` would swallow it.
 */
@Roles(UserRole.SELLER)
@Controller('seller/chat-auto-reply')
export class ChatAutoReplyController {
  constructor(private readonly chats: ChatsService) {}

  @Get()
  get(@CurrentUser('id') sellerId: string) {
    return this.chats.autoReply(sellerId);
  }

  @Put()
  set(@CurrentUser('id') sellerId: string, @Body() dto: AutoReplyDto) {
    return this.chats.setAutoReply(sellerId, dto);
  }
}
