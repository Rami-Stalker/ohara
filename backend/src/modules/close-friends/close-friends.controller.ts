import {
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
import { IsOptional, IsString, MaxLength } from 'class-validator';
import { CurrentUser } from '../../common/decorators/current-user.decorator';
import { SelfScoped } from '../../common/decorators/self-scoped.decorator';
import { CloseFriendsService } from './close-friends.service';

class CloseFriendSuggestionsQuery {
  @IsOptional()
  @IsString()
  @MaxLength(60)
  q?: string;
}

/** `/close-friends` — her list, and only hers. */
@SelfScoped('the list is keyed by the caller; no route reads another person’s list')
@Controller('close-friends')
export class CloseFriendsController {
  constructor(private readonly closeFriends: CloseFriendsService) {}

  @Get()
  list(@CurrentUser('id') userId: string) {
    return this.closeFriends.list(userId);
  }

  @Get('suggestions')
  suggestions(
    @CurrentUser('id') userId: string,
    @Query() query: CloseFriendSuggestionsQuery,
  ) {
    return this.closeFriends.suggestions(userId, query.q);
  }

  @Put(':userId')
  @HttpCode(HttpStatus.OK)
  add(
    @CurrentUser('id') userId: string,
    @Param('userId', ParseUUIDPipe) friendId: string,
  ) {
    return this.closeFriends.add(userId, friendId);
  }

  @Delete(':userId')
  @HttpCode(HttpStatus.OK)
  remove(
    @CurrentUser('id') userId: string,
    @Param('userId', ParseUUIDPipe) friendId: string,
  ) {
    return this.closeFriends.remove(userId, friendId);
  }
}
