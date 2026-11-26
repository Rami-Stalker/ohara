import { Type } from 'class-transformer';
import {
  IsEnum,
  IsIn,
  IsNumber,
  IsOptional,
  IsString,
  Matches,
  MaxLength,
  Min,
  MinLength,
} from 'class-validator';
import {
  Currency,
  InstallmentPlanStatus,
  PaymentMethodType,
} from '@prisma/client';

/** `GET /installments/quote?amount=&currency=` — what a total would split into. */
export class QuoteInstallmentsDto {
  @Type(() => Number)
  @IsNumber({ maxDecimalPlaces: 4 })
  @Min(0)
  amount!: number;

  @IsEnum(Currency)
  currency!: Currency;
}

/** Paying one instalment. A reference is required for a transfer. */
export class PayInstallmentDto {
  @IsIn([
    PaymentMethodType.PLATFORM_WALLET,
    PaymentMethodType.BANK_TRANSFER,
    PaymentMethodType.HAWALA,
  ])
  method!: PaymentMethodType;

  @IsOptional()
  @IsString()
  @MinLength(3)
  @MaxLength(64)
  @Matches(/^[\w؀-ۿ][\w؀-ۿ\s\-/.]*$/u, {
    message: 'reference contains characters that are not part of a receipt number',
  })
  reference?: string;
}

export class AdminPlansQueryDto {
  @IsOptional()
  @IsEnum(InstallmentPlanStatus)
  status?: InstallmentPlanStatus;
}

export class ConfirmInstallmentTransferDto {
  @IsOptional()
  @IsString()
  @MaxLength(200)
  note?: string;
}

export class RejectInstallmentTransferDto {
  @IsString()
  @MinLength(3)
  @MaxLength(200)
  reason!: string;
}
