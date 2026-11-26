import {
  Body,
  Controller,
  Get,
  HttpCode,
  HttpException,
  HttpStatus,
  Param,
  ParseUUIDPipe,
  Post,
  Res,
} from '@nestjs/common';
import { Throttle } from '@nestjs/throttler';
import { Type } from 'class-transformer';
import {
  IsLatitude,
  IsLongitude,
  IsOptional,
  IsString,
  MaxLength,
  MinLength,
} from 'class-validator';
import { Response } from 'express';
import { CurrentUser } from '../../../common/decorators/current-user.decorator';
import { Public } from '../../../common/decorators/public.decorator';
import { SelfScoped } from '../../../common/decorators/self-scoped.decorator';
import { PhoneField } from '../../../common/phone/phone';
import { renderGiftClaimPage, renderMessagePage } from '../../links/landing-page';
import { GiftClaimsService } from './gift-claims.service';

export class ClaimGiftDto {
  @PhoneField()
  phone!: string;

  @IsString()
  @MinLength(2)
  @MaxLength(80)
  city!: string;

  @IsString()
  @MinLength(3)
  @MaxLength(300)
  address_line!: string;

  @IsOptional()
  @IsString()
  @MaxLength(80)
  district?: string;

  @IsOptional()
  @IsString()
  @MaxLength(200)
  landmark?: string;

  @IsOptional()
  @Type(() => Number)
  @IsLatitude()
  latitude?: number;

  @IsOptional()
  @Type(() => Number)
  @IsLongitude()
  longitude?: number;
}

/**
 * «هدية برابط».
 *
 * Two doors to the same claim: `/gifts/:token` is JSON for the app, and
 * `/gift/:token` is a small page for a recipient who has never installed
 * Ohara — which is most recipients. The token is the only secret; the phone
 * number the buyer gave is the second factor, checked on submit. Both are
 * throttled, so a token cannot be guessed and a phone cannot be brute-forced.
 */
@SelfScoped('a gift is reached by its unguessable token; the buyer route is scoped to her order')
@Controller('')
export class GiftsController {
  constructor(private readonly gifts: GiftClaimsService) {}

  // ── The buyer ───────────────────────────────────────────────────────────

  @Get('orders/:id/gift-link')
  forBuyer(
    @CurrentUser('id') userId: string,
    @Param('id', ParseUUIDPipe) orderId: string,
  ) {
    return this.gifts.forBuyer(userId, orderId);
  }

  // ── The recipient, in the app ──────────────────────────────────────────

  @Public()
  @Throttle({ default: { limit: 30, ttl: 60_000 } })
  @Get('gifts/:token')
  preview(@Param('token') token: string) {
    return this.gifts.preview(token);
  }

  @Public()
  @Throttle({ default: { limit: 10, ttl: 60_000 } })
  @Post('gifts/:token/claim')
  @HttpCode(HttpStatus.OK)
  claim(@Param('token') token: string, @Body() dto: ClaimGiftDto) {
    return this.gifts.claim(token, dto);
  }

  // ── The recipient, in a browser ────────────────────────────────────────

  @Public()
  @Throttle({ default: { limit: 30, ttl: 60_000 } })
  @Get('gift/:token')
  async page(@Param('token') token: string, @Res() res: Response) {
    await this.renderPage(token, res, null, {});
  }

  /**
   * The form posts here as `application/x-www-form-urlencoded`. Validated by
   * the same DTO through the global pipe; a refusal is shown on the page
   * rather than as JSON, with what she typed kept.
   */
  @Public()
  @Throttle({ default: { limit: 10, ttl: 60_000 } })
  @Post('gift/:token')
  async submit(
    @Param('token') token: string,
    @Body() body: Record<string, string>,
    @Res() res: Response,
  ) {
    try {
      await this.gifts.claim(token, {
        phone: body.phone ?? '',
        city: body.city ?? '',
        address_line: body.address_line ?? '',
        district: body.district || null,
        landmark: body.landmark || null,
      });
    } catch (error) {
      const message =
        error instanceof HttpException
          ? this.messageOf(error)
          : 'صار خلل عندنا. جرّبي بعد شوي.';
      await this.renderPage(token, res, message, body);
      return;
    }
    this.headers(res);
    res.status(200).send(
      renderMessagePage({
        canonicalUrl: this.gifts.linkFor(token),
        headline: 'وصلنا عنوانكِ 🎁',
        detail: 'الهدية بتتجهّز وبتوصلكِ قريباً. رح يتواصل معكِ المندوب قبل التوصيل.',
      }),
    );
  }

  private async renderPage(
    token: string,
    res: Response,
    error: string | null,
    values: Record<string, string>,
  ): Promise<void> {
    this.headers(res);
    let preview: Awaited<ReturnType<GiftClaimsService['preview']>>;
    try {
      preview = await this.gifts.preview(token);
    } catch {
      res.status(404).send(
        renderMessagePage({
          canonicalUrl: this.gifts.linkFor(token),
          headline: 'ما لقينا هالهدية',
          detail: 'يمكن الرابط ناقص. اطلبي من اللي بعتتلك ياه تبعتو مرة تانية.',
        }),
      );
      return;
    }
    res.status(200).send(
      renderGiftClaimPage({
        canonicalUrl: this.gifts.linkFor(token),
        action: `/gift/${encodeURIComponent(token)}`,
        preview,
        error,
        values,
      }),
    );
  }

  private messageOf(error: HttpException): string {
    const response = error.getResponse();
    if (typeof response === 'object' && response && 'message' in response) {
      const message = (response as { message: unknown }).message;
      if (typeof message === 'string' && /[؀-ۿ]/.test(message)) {
        return message;
      }
    }
    return 'تأكّدي من الرقم والعنوان وجرّبي مرة تانية.';
  }

  /** A form on this origin, and nothing else — no script at all. */
  private headers(res: Response): void {
    res.type('text/html; charset=utf-8');
    res.setHeader(
      'Content-Security-Policy',
      [
        "default-src 'none'",
        'img-src https: data:',
        "style-src 'unsafe-inline'",
        "script-src 'none'",
        "base-uri 'none'",
        "form-action 'self'",
        "frame-ancestors 'none'",
      ].join('; '),
    );
    // Personal: never cached, never indexed.
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('X-Robots-Tag', 'noindex');
    res.setHeader('X-Content-Type-Options', 'nosniff');
  }
}
