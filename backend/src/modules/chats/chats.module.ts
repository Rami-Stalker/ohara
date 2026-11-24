import { Module } from '@nestjs/common';
import { JwtModule } from '@nestjs/jwt';
import { NotificationsModule } from '../notifications/notifications.module';
import { ChatRealtimeGateway } from './chat-realtime.gateway';
import { ChatsController } from './chats.controller';
import { ChatsService } from './chats.service';
import { ScheduledMessagesController } from './scheduled-messages.controller';
import { ScheduledMessagesScheduler } from './scheduled-messages.scheduler';
import { ScheduledMessagesService } from './scheduled-messages.service';

@Module({
  imports: [JwtModule.register({}), NotificationsModule],
  controllers: [ChatsController, ScheduledMessagesController],
  providers: [
    ChatsService,
    ChatRealtimeGateway,
    ScheduledMessagesService,
    ScheduledMessagesScheduler,
  ],
  exports: [ChatsService],
})
export class ChatsModule {}
