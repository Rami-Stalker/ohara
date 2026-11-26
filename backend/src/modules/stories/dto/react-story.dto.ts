import {
  IsBoolean,
  IsInt,
  IsOptional,
  IsString,
  Max,
  MaxLength,
  Min,
  MinLength,
} from 'class-validator';

export class ReactStoryDto {
  /** A single emoji (kept short to allow multi-codepoint glyphs). */
  @IsString()
  @MinLength(1)
  @MaxLength(8)
  emoji!: string;
}

/** Answering one sticker: a poll's option, a question, or a reminder. */
export class StickerResponseDto {
  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(3)
  option_index?: number;

  @IsOptional()
  @IsString()
  @MinLength(1)
  @MaxLength(300)
  text?: string;

  @IsOptional()
  @IsBoolean()
  remind?: boolean;
}
