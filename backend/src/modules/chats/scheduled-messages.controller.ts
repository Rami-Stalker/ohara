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
} from '@nestjs/common';
import { CurrentUser } from '../../common/decorators/current-user.decorator';
import { SelfScoped } from '../../common/decorators/self-scoped.decorator';
import { ScheduleMessageDto } from './dto/chat.dto';
import { ScheduledMessagesService } from './scheduled-messages.service';

@SelfScoped(
  'ScheduledMessagesService checks participation and keys every row on its sender',
)
@Controller('chats/:id/scheduled')
export class ScheduledMessagesController {
  constructor(private readonly scheduled: ScheduledMessagesService) {}

  @Get()
  list(
    @Param('id', ParseUUIDPipe) id: string,
    @CurrentUser('id') userId: string,
  ) {
    return this.scheduled.list(id, userId);
  }

  @Post()
  @HttpCode(HttpStatus.CREATED)
  schedule(
    @Param('id', ParseUUIDPipe) id: string,
    @CurrentUser('id') userId: string,
    @Body() dto: ScheduleMessageDto,
  ) {
    return this.scheduled.schedule(id, userId, dto);
  }

  @Post(':scheduledId/send')
  @HttpCode(HttpStatus.OK)
  sendNow(
    @Param('id', ParseUUIDPipe) id: string,
    @Param('scheduledId', ParseUUIDPipe) scheduledId: string,
    @CurrentUser('id') userId: string,
  ) {
    return this.scheduled.sendNow(id, userId, scheduledId);
  }

  @Delete(':scheduledId')
  @HttpCode(HttpStatus.OK)
  cancel(
    @Param('id', ParseUUIDPipe) id: string,
    @Param('scheduledId', ParseUUIDPipe) scheduledId: string,
    @CurrentUser('id') userId: string,
  ) {
    return this.scheduled.cancel(id, userId, scheduledId);
  }
}
