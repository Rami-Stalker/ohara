import { Transform, Type } from 'class-transformer';
import {
  ArrayMaxSize,
  ArrayMinSize,
  IsArray,
  IsBoolean,
  IsEnum,
  IsIn,
  IsInt,
  IsLatitude,
  IsLongitude,
  IsNumber,
  IsOptional,
  IsString,
  IsUUID,
  Matches,
  Max,
  MaxLength,
  Min,
  MinLength,
  ValidateNested,
} from 'class-validator';
import {
  Currency,
  MediaType,
  RentalCategory,
  RentalFulfilment,
  RentalShopStatus,
} from '@prisma/client';
import { PaginationDto } from '../../../common/dto/pagination.dto';

const LOCAL_DATE = /^\d{4}-\d{2}-\d{2}$/;
const TIME_OF_DAY = /^([01]\d|2[0-3]):([0-5]\d)$/;

const upper = ({ value }: { value: unknown }) =>
  typeof value === 'string' ? value.toUpperCase() : value;
const bool = ({ value }: { value: unknown }) => value === true || value === 'true';

// ── Browsing ────────────────────────────────────────────────────────────────

/** The shop directory. Every filter narrows; an empty query is every live shop. */
export class RentalShopQueryDto extends PaginationDto {
  @IsOptional() @IsString() @MaxLength(120)
  q?: string;

  @IsOptional() @IsString() @MaxLength(80)
  governorate?: string;

  @IsOptional() @IsString() @MaxLength(80)
  city?: string;

  @IsOptional() @Transform(upper) @IsEnum(RentalCategory)
  category?: RentalCategory;

  /** Only shops that bring it to her door. */
  @IsOptional() @Transform(bool) @IsBoolean()
  delivers?: boolean;

  @IsOptional() @Type(() => Number) @IsNumber() @Min(0) @Max(5)
  min_rating?: number;

  @IsOptional() @IsString() @Matches(/^(rating|reviews|newest|price_asc|price_desc)$/)
  sort?: string;
}

/**
 * «فستان لعرس الخميس، مقاس ٣٨، تحت ١٠٠ ألف» — the question a renter actually
 * asks, across every shop at once. `start_date` and `end_date` together keep
 * only pieces with a unit of the size free for the whole range.
 */
export class RentalItemQueryDto extends PaginationDto {
  @IsOptional() @IsString() @MaxLength(120)
  q?: string;

  @IsOptional() @Transform(upper) @IsEnum(RentalCategory)
  category?: RentalCategory;

  @IsOptional() @IsString() @MaxLength(24)
  size?: string;

  @IsOptional() @IsString() @MaxLength(80)
  governorate?: string;

  @IsOptional() @IsString() @MaxLength(80)
  city?: string;

  @IsOptional() @IsUUID()
  shop_id?: string;

  /** Both in SYP, against the normalised `price_syp`. */
  @IsOptional() @Type(() => Number) @IsNumber() @Min(0)
  min_price?: number;

  @IsOptional() @Type(() => Number) @IsNumber() @Min(0)
  max_price?: number;

  @IsOptional() @Matches(LOCAL_DATE, { message: 'start_date must be YYYY-MM-DD' })
  start_date?: string;

  @IsOptional() @Matches(LOCAL_DATE, { message: 'end_date must be YYYY-MM-DD' })
  end_date?: string;

  @IsOptional() @IsString() @Matches(/^(popular|newest|price_asc|price_desc|rating)$/)
  sort?: string;
}

export class RentalCalendarQueryDto {
  @IsOptional() @Matches(LOCAL_DATE, { message: 'from must be YYYY-MM-DD' })
  from?: string;

  @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(120)
  days = 60;
}

export class RentalQuoteQueryDto {
  @IsUUID()
  variant_id!: string;

  @Matches(LOCAL_DATE, { message: 'start_date must be YYYY-MM-DD' })
  start_date!: string;

  @Matches(LOCAL_DATE, { message: 'end_date must be YYYY-MM-DD' })
  end_date!: string;

  @IsOptional() @Transform(upper) @IsEnum(RentalFulfilment)
  fulfilment?: RentalFulfilment;
}

// ── Booking ─────────────────────────────────────────────────────────────────

export class CreateRentalBookingDto {
  @IsUUID()
  variant_id!: string;

  @Matches(LOCAL_DATE, { message: 'start_date must be YYYY-MM-DD' })
  start_date!: string;

  @Matches(LOCAL_DATE, { message: 'end_date must be YYYY-MM-DD' })
  end_date!: string;

  @IsOptional() @Transform(upper) @IsEnum(RentalFulfilment)
  fulfilment?: RentalFulfilment;

  @IsOptional() @IsUUID()
  address_id?: string;

  @IsOptional() @IsString() @MaxLength(500)
  note?: string;
}

export class RentalBookingQueryDto extends PaginationDto {
  @IsOptional()
  @IsString()
  @Matches(
    /^(upcoming|active|past|attention|REQUESTED|CONFIRMED|PICKED_UP|RETURNED|COMPLETED|CANCELLED|DECLINED|NO_SHOW)$/,
  )
  filter?: string;

  /** Bookings with a pickup or a return on this local date. */
  @IsOptional() @Matches(LOCAL_DATE, { message: 'date must be YYYY-MM-DD' })
  date?: string;
}

export class RescheduleRentalDto {
  @Matches(LOCAL_DATE, { message: 'start_date must be YYYY-MM-DD' })
  start_date!: string;

  @Matches(LOCAL_DATE, { message: 'end_date must be YYYY-MM-DD' })
  end_date!: string;

  @IsOptional() @IsString() @MaxLength(300)
  reason?: string;
}

export class CancelRentalDto {
  @IsOptional() @IsString() @MaxLength(300)
  reason?: string;
}

export class RentalShopNoteDto {
  @IsOptional() @IsString() @MaxLength(500)
  note?: string;
}

export class DeclineRentalDto {
  @IsString() @MinLength(2) @MaxLength(300)
  reason!: string;
}

/**
 * Closing a rental at the counter: the deposit is settled, less anything kept
 * for damage, and a late fee may be waived.
 */
export class CompleteRentalDto {
  /** Kept from the deposit, in the booking's currency. Zero is the norm. */
  @IsOptional() @Type(() => Number) @IsNumber() @Min(0)
  deposit_deduction?: number;

  @IsOptional() @IsString() @MaxLength(500)
  deduction_reason?: string;

  /** The shop forgives the late days. */
  @IsOptional() @Transform(bool) @IsBoolean()
  waive_late_fee?: boolean;

  @IsOptional() @IsString() @MaxLength(500)
  note?: string;
}

export class ReviewRentalDto {
  @Type(() => Number) @IsInt() @Min(1) @Max(5)
  rating!: number;

  @IsOptional() @IsIn(['small', 'true', 'large'])
  fit?: 'small' | 'true' | 'large';

  @IsOptional() @IsString() @MaxLength(1000)
  body?: string;
}

export class ReplyToRentalReviewDto {
  @IsString() @MinLength(1) @MaxLength(1000)
  body!: string;
}

export class OwnRentalReviewsQueryDto extends PaginationDto {
  @IsOptional() @Transform(bool) @IsBoolean()
  unanswered?: boolean;
}

// ── Running a shop ──────────────────────────────────────────────────────────

export class UpsertRentalShopDto {
  @IsString() @MinLength(2) @MaxLength(120)
  name!: string;

  @IsOptional() @IsString() @MaxLength(160)
  tagline?: string;

  @IsOptional() @IsString() @MaxLength(2000)
  about?: string;

  @IsString() @MinLength(2) @MaxLength(80)
  governorate!: string;

  @IsString() @MinLength(2) @MaxLength(80)
  city!: string;

  @IsOptional() @IsString() @MaxLength(80)
  district?: string;

  @IsString() @MinLength(3) @MaxLength(300)
  address_line!: string;

  @IsOptional() @IsString() @MaxLength(160)
  landmark?: string;

  @IsOptional() @Type(() => Number) @IsLatitude()
  latitude?: number;

  @IsOptional() @Type(() => Number) @IsLongitude()
  longitude?: number;

  @IsOptional() @IsString() @MaxLength(32)
  phone?: string;

  @IsOptional() @IsString() @MaxLength(32)
  whatsapp?: string;

  @IsOptional() @IsString() @MaxLength(500)
  logo_url?: string;

  @IsOptional() @IsString() @MaxLength(500)
  cover_url?: string;

  @IsOptional() @IsArray() @ArrayMaxSize(6) @IsInt({ each: true }) @Min(0, { each: true }) @Max(6, { each: true })
  closed_weekdays?: number[];

  @IsOptional() @Matches(TIME_OF_DAY, { message: 'opens_at must be HH:mm' })
  opens_at?: string;

  @IsOptional() @Matches(TIME_OF_DAY, { message: 'closes_at must be HH:mm' })
  closes_at?: string;

  @IsOptional() @Type(() => Number) @IsInt() @Min(0) @Max(30)
  lead_days?: number;

  @IsOptional() @Type(() => Number) @IsInt() @Min(7) @Max(365)
  horizon_days?: number;

  @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(30)
  min_rental_days?: number;

  @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(60)
  max_rental_days?: number;

  @IsOptional() @Type(() => Number) @IsInt() @Min(0) @Max(14)
  cleaning_buffer_days?: number;

  @IsOptional() @Type(() => Number) @IsInt() @Min(0) @Max(336)
  cancellation_hours?: number;

  @IsOptional() @Transform(bool) @IsBoolean()
  instant_booking?: boolean;

  @IsOptional() @Transform(bool) @IsBoolean()
  delivers?: boolean;

  @IsOptional() @Type(() => Number) @IsNumber() @Min(0)
  delivery_fee?: number;

  @IsOptional() @Transform(bool) @IsBoolean()
  offers_alterations?: boolean;

  @IsOptional() @IsString() @MaxLength(4000)
  rental_terms?: string;

  @IsOptional() @Transform(upper) @IsEnum(Currency)
  currency?: Currency;

  @IsOptional() @Transform(upper) @IsEnum(RentalShopStatus)
  status?: RentalShopStatus;
}

export class RentalVariantDto {
  /** Present when editing an existing size; absent for a new one. */
  @IsOptional() @IsUUID()
  id?: string;

  @IsString() @MinLength(1) @MaxLength(24)
  size!: string;

  @Type(() => Number) @IsInt() @Min(0) @Max(100)
  quantity!: number;

  @IsOptional() @Type(() => Number) @IsInt() @Min(30) @Max(250)
  bust_cm?: number;

  @IsOptional() @Type(() => Number) @IsInt() @Min(30) @Max(250)
  waist_cm?: number;

  @IsOptional() @Type(() => Number) @IsInt() @Min(30) @Max(250)
  hips_cm?: number;

  @IsOptional() @Type(() => Number) @IsInt() @Min(10) @Max(300)
  length_cm?: number;

  @IsOptional() @Transform(bool) @IsBoolean()
  is_active?: boolean;
}

export class MediaItemDto {
  @IsString() @MinLength(1) @MaxLength(500)
  url!: string;

  @IsOptional() @IsEnum(MediaType)
  type?: MediaType;
}

export class UpsertRentalItemDto {
  @IsString() @MinLength(2) @MaxLength(140)
  title!: string;

  @IsOptional() @IsString() @MaxLength(3000)
  description?: string;

  @Transform(upper) @IsEnum(RentalCategory)
  category!: RentalCategory;

  @IsOptional() @IsString() @MaxLength(60)
  color?: string;

  @IsOptional() @IsString() @MaxLength(120)
  designer?: string;

  @IsOptional() @IsString() @MaxLength(120)
  material?: string;

  @IsOptional() @IsString() @MaxLength(500)
  includes?: string;

  @Type(() => Number) @IsNumber() @Min(0)
  price!: number;

  @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(30)
  base_period_days?: number;

  /** Null clears it: the base period becomes the longest rental. */
  @IsOptional() @Type(() => Number) @IsNumber() @Min(0)
  extra_day_price?: number | null;

  @IsOptional() @Type(() => Number) @IsNumber() @Min(0)
  deposit?: number;

  @IsOptional() @Type(() => Number) @IsNumber() @Min(0)
  late_fee_per_day?: number | null;

  @IsOptional() @Type(() => Number) @IsNumber() @Min(0)
  retail_value?: number | null;

  @IsOptional() @IsString() @MaxLength(500)
  size_notes?: string;

  @IsOptional() @IsString() @MaxLength(500)
  care_notes?: string;

  @IsOptional() @Transform(bool) @IsBoolean()
  is_active?: boolean;

  @IsOptional() @Type(() => Number) @IsInt() @Min(0)
  sort_order?: number;

  /** The whole size grid. A size left out of an edit is retired, not deleted. */
  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(30)
  @ValidateNested({ each: true })
  @Type(() => RentalVariantDto)
  variants!: RentalVariantDto[];

  /** The whole gallery, in order. Omitted on an edit, it is left as it is. */
  @IsOptional()
  @IsArray()
  @ArrayMaxSize(12)
  @ValidateNested({ each: true })
  @Type(() => MediaItemDto)
  media?: MediaItemDto[];
}

export class SetRentalShopMediaDto {
  @IsArray()
  @ArrayMaxSize(12)
  @ValidateNested({ each: true })
  @Type(() => MediaItemDto)
  items!: MediaItemDto[];
}

export class CreateRentalClosureDto {
  @Matches(LOCAL_DATE, { message: 'date must be YYYY-MM-DD' })
  date!: string;

  @IsOptional() @IsString() @MaxLength(160)
  reason?: string;
}

export class AdminRentalShopStatusDto {
  @Transform(upper) @IsEnum(RentalShopStatus)
  status!: RentalShopStatus;

  @IsOptional() @IsString() @MaxLength(300)
  reason?: string;
}

export class AdminRentalShopQueryDto extends RentalShopQueryDto {
  @IsOptional() @Transform(upper) @IsEnum(RentalShopStatus)
  status?: RentalShopStatus;
}
