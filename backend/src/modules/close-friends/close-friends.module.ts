import { Module } from '@nestjs/common';
import { CloseFriendsController } from './close-friends.controller';
import { CloseFriendsService } from './close-friends.service';

/**
 * «المقرّبات». The list only; who may see what is decided by the content
 * platform's one visibility rule, which reads the same table.
 */
@Module({
  controllers: [CloseFriendsController],
  providers: [CloseFriendsService],
  exports: [CloseFriendsService],
})
export class CloseFriendsModule {}
