import { Type } from 'class-transformer';
import {
  IsBoolean,
  IsIn,
  IsEnum,
  IsLatitude,
  IsLongitude,
  IsNotEmpty,
  IsOptional,
  IsString,
  Matches,
  MaxLength,
  MinLength,
  IsUUID,
  ValidateIf,
  ValidateNested,
} from 'class-validator';
import { Currency, PaymentMethodType } from '@prisma/client';
import { PHONE_REGEX } from '../../../common/constants';
import { PhoneField } from '../../../common/phone/phone';

export class ShippingDetailsDto {
  @IsString()
  @MinLength(2)
  @MaxLength(120)
  recipient_name!: string;

  @IsString()
  @Matches(PHONE_REGEX, { message: 'recipient_phone must be a valid phone number' })
  recipient_phone!: string;

  @IsString()
  @MinLength(2)
  governorate!: string;

  @IsString()
  @MinLength(2)
  city!: string;

  /** Q53 P2 — district and rural flag drive the shipping zone. */
  @IsOptional()
  @IsString()
  @MaxLength(120)
  district?: string;

  @IsOptional()
  @IsBoolean()
  is_rural?: boolean;

  @IsString()
  @MinLength(4)
  @MaxLength(300)
  address_line!: string;

  @IsOptional()
  @IsString()
  @MaxLength(200)
  landmark?: string;

  /** The map pin, when she dropped one. Sent as a pair; half a pin is ignored. */
  @IsOptional()
  @Type(() => Number)
  @IsLatitude()
  latitude?: number | null;

  @IsOptional()
  @Type(() => Number)
  @IsLongitude()
  longitude?: number | null;
}

/** «إرسال كهدية» — the card, the wrapping, and how it is signed. */
export class GiftDetailsDto {
  @IsOptional()
  @IsString()
  @MaxLength(300, { message: 'رسالة البطاقة طويلة — خليها أقل من ٣٠٠ حرف' })
  message?: string;

  /// How the card is signed. Ignored when [anonymous].
  @IsOptional()
  @IsString()
  @MaxLength(60)
  from_name?: string;

  @IsOptional()
  @IsBoolean()
  anonymous?: boolean;

  @IsOptional()
  @IsBoolean()
  wrap?: boolean;

  /// No invoice or price in the parcel. On unless she turns it off.
  @IsOptional()
  @IsBoolean()
  hide_prices?: boolean;

  /**
   * «هدية برابط» — she does not know the address. The recipient writes it
   * herself through a link; only her name, phone and governorate (which
   * prices the delivery) are given here, and `shipping` is not sent.
   */
  @IsOptional()
  @IsBoolean()
  recipient_fills_address?: boolean;

  @ValidateIf((gift: GiftDetailsDto) => gift.recipient_fills_address === true)
  @IsString()
  @MinLength(2)
  @MaxLength(80)
  recipient_name?: string;

  @ValidateIf((gift: GiftDetailsDto) => gift.recipient_fills_address === true)
  @PhoneField()
  recipient_phone?: string;

  @ValidateIf((gift: GiftDetailsDto) => gift.recipient_fills_address === true)
  @IsString()
  @IsNotEmpty()
  @MaxLength(60)
  governorate?: string;

  @IsOptional()
  @IsString()
  @MaxLength(80)
  district?: string;

  @IsOptional()
  @IsBoolean()
  is_rural?: boolean;
}

export class CreateOrderDto {
  /// Sent to someone else; see [GiftDetailsDto].
  @IsOptional()
  @ValidateNested()
  @Type(() => GiftDetailsDto)
  gift?: GiftDetailsDto;

  /**
   * One of her saved addresses, instead of typing it again.
   *
   * When present the server reads the address itself rather than trusting a
   * copy the client sent alongside it — a client that can post both is a
   * client that can post a different address than the one it displayed.
   */
  @IsOptional()
  @IsUUID()
  address_id?: string;

  /**
   * A typed-in address. Optional only because [address_id] may stand in its
   * place; the service refuses a request carrying neither.
   */
  @IsOptional()
  @ValidateNested()
  @Type(() => ShippingDetailsDto)
  shipping?: ShippingDetailsDto;

  /** Q57 — keep what she just typed, so the next order is two taps. */
  @IsOptional()
  @IsBoolean()
  save_address?: boolean;

  @IsEnum(PaymentMethodType)
  payment_method!: PaymentMethodType;

  /**
   * «قسّطيها» — split the order into a down payment, paid now on
   * `payment_method`, and this many monthly instalments. Absent for an order
   * paid in full. Eligibility and the split are decided on the server; see
   * `InstallmentsService.prepareForCheckout`.
   */
  @IsOptional()
  @IsIn([2, 3, 4])
  installment_count?: number;

  /** Q49 P1 — the customer may be charged in SYP or USD. */
  @IsOptional()
  @IsEnum(Currency)
  currency?: Currency;

  @IsOptional()
  @IsBoolean()
  is_express?: boolean;

  /** Q44 P1 — hide the customer's identity from the sellers. */
  @IsOptional()
  @IsBoolean()
  privacy_mask?: boolean;

  @IsOptional()
  @IsString()
  coupon_code?: string;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  delivery_instructions?: string;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  notes?: string;
}
