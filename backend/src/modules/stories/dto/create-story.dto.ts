import { Type } from 'class-transformer';
import {
  ArrayMaxSize,
  IsArray,
  IsEnum,
  IsIn,
  IsISO8601,
  IsNumber,
  IsOptional,
  IsString,
  IsUrl,
  Max,
  MaxLength,
  Min,
  ValidateNested,
} from 'class-validator';
import { MediaType } from '@prisma/client';
import { MediaUrlField } from '../../../common/dto/media-url.decorator';
import { MAX_STICKERS_PER_STORY } from '../story-stickers';

/**
 * One interactive sticker as the author builds it. Shape only — the rules a
 * kind adds (a poll's option count, a countdown in the future) are checked
 * by `buildStickers`, which also gives each sticker its id.
 */
export class StoryStickerDto {
  @IsIn(['poll', 'question', 'countdown'])
  kind!: 'poll' | 'question' | 'countdown';

  @IsOptional()
  @IsNumber()
  @Min(0)
  @Max(1)
  x?: number;

  @IsOptional()
  @IsNumber()
  @Min(0)
  @Max(1)
  y?: number;

  @IsOptional()
  @IsString()
  @MaxLength(80)
  question?: string;

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(4)
  @IsString({ each: true })
  @MaxLength(40, { each: true })
  options?: string[];

  @IsOptional()
  @IsString()
  @MaxLength(80)
  prompt?: string;

  @IsOptional()
  @IsString()
  @MaxLength(80)
  title?: string;

  @IsOptional()
  @IsISO8601()
  ends_at?: string;
}

export class CreateStoryDto {
  @MediaUrlField()
  media_url!: string;

  @IsOptional()
  @IsUrl()
  link?: string | null;

  @IsOptional()
  @IsEnum(MediaType)
  type?: MediaType;

  /** «المقرّبات» — only the people on her close-friends list see it. */
  @IsOptional()
  @IsIn(['everyone', 'close_friends'])
  audience?: 'everyone' | 'close_friends';

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(MAX_STICKERS_PER_STORY)
  @ValidateNested({ each: true })
  @Type(() => StoryStickerDto)
  stickers?: StoryStickerDto[];
}
