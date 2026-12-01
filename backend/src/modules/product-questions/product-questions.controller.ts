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
import { Type } from 'class-transformer';
import { IsInt, IsOptional, IsString, Max, MaxLength, Min } from 'class-validator';
import { CurrentUser } from '../../common/decorators/current-user.decorator';
import { OptionalAuth } from '../../common/decorators/optional-auth.decorator';
import { Roles } from '../../common/decorators/roles.decorator';
import { SelfScoped } from '../../common/decorators/self-scoped.decorator';
import { ProductQuestionsService } from './product-questions.service';

class QuestionsQuery {
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  page?: number;

  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  @Max(30)
  limit?: number;
}

class TextDto {
  @IsString()
  @MaxLength(600)
  text!: string;
}

/**
 * «أسئلة وأجوبة». Reading is public; asking needs an account; answering
 * needs to be the boutique or a buyer (checked in the service).
 */
@SelfScoped('questions are public; writes are checked against the caller in the service')
@Controller('')
export class ProductQuestionsController {
  constructor(private readonly qa: ProductQuestionsService) {}

  @OptionalAuth()
  @Get('products/:id/questions')
  list(
    @Param('id', ParseUUIDPipe) productId: string,
    @Query() query: QuestionsQuery,
    @CurrentUser('id') viewerId?: string,
  ) {
    return this.qa.list(productId, viewerId, query.page ?? 1, query.limit ?? 10);
  }

  @Throttle({ default: { limit: 20, ttl: 60_000 } })
  @Post('products/:id/questions')
  ask(
    @CurrentUser('id') userId: string,
    @Param('id', ParseUUIDPipe) productId: string,
    @Body() dto: TextDto,
  ) {
    return this.qa.ask(userId, productId, dto.text);
  }

  @Throttle({ default: { limit: 30, ttl: 60_000 } })
  @Post('questions/:id/answers')
  answer(
    @CurrentUser('id') userId: string,
    @Param('id', ParseUUIDPipe) questionId: string,
    @Body() dto: TextDto,
  ) {
    return this.qa.answer(userId, questionId, dto.text);
  }

  @Post('answers/:id/helpful')
  @HttpCode(HttpStatus.OK)
  helpful(
    @CurrentUser('id') userId: string,
    @Param('id', ParseUUIDPipe) answerId: string,
  ) {
    return this.qa.toggleHelpful(userId, answerId);
  }

  @Delete('questions/:id')
  @HttpCode(HttpStatus.OK)
  remove(
    @CurrentUser('id') userId: string,
    @Param('id', ParseUUIDPipe) questionId: string,
  ) {
    return this.qa.remove(userId, questionId);
  }

  @Delete('admin/questions/:id')
  @HttpCode(HttpStatus.OK)
  @Roles(UserRole.SUPER_ADMIN, UserRole.ADMIN, UserRole.CONTENT_MODERATOR)
  hideQuestion(@Param('id', ParseUUIDPipe) id: string) {
    return this.qa.hide('question', id);
  }

  @Delete('admin/answers/:id')
  @HttpCode(HttpStatus.OK)
  @Roles(UserRole.SUPER_ADMIN, UserRole.ADMIN, UserRole.CONTENT_MODERATOR)
  hideAnswer(@Param('id', ParseUUIDPipe) id: string) {
    return this.qa.hide('answer', id);
  }
}
