import { Controller, Get, NotFoundException, Param, Query, Res } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { Throttle } from '@nestjs/throttler';
import type { Response } from 'express';

import { Public } from '../../common/decorators/public.decorator';
import { escapeHtml } from '../links/landing-page';
import { PoliciesService } from './policies.service';
import {
  accountDeletionBody,
  renderLegalPage,
  renderPolicyMarkdown,
} from './policy-pages';

type Locale = 'ar' | 'en';
const localeOf = (lang?: string): Locale => (lang === 'en' ? 'en' : 'ar');

/**
 * Browser-readable policy pages, for the links a store listing must carry:
 *
 * - `/legal/privacy` (or any published policy slug) — the privacy policy URL.
 * - `/account-deletion` — the web route to request account deletion.
 *
 * `?lang=en` switches language; Arabic is the default and authoritative text.
 */
@Controller()
export class PolicyPagesController {
  constructor(
    private readonly policies: PoliciesService,
    private readonly config: ConfigService,
  ) {}

  @Public()
  @Throttle({ default: { limit: 120, ttl: 60_000 } })
  @Get('legal/:slug')
  async policy(
    @Param('slug') slug: string,
    @Query('lang') lang: string | undefined,
    @Res() res: Response,
  ) {
    const locale = localeOf(lang);
    try {
      const doc = await this.policies.document(slug, locale);
      const effective = doc.history.find((h) => h.is_current)?.effective_at;
      const footer = effective
        ? `${locale === 'ar' ? 'سارية منذ' : 'Effective'} ${escapeHtml(effective.slice(0, 10))}`
        : undefined;
      this.send(res, 200, renderLegalPage({
        locale,
        title: doc.title,
        bodyHtml: renderPolicyMarkdown(doc.body),
        footer,
      }));
    } catch (error) {
      if (!(error instanceof NotFoundException)) throw error;
      this.send(res, 404, renderLegalPage({
        locale,
        title: locale === 'ar' ? 'الصفحة غير موجودة' : 'Page not found',
        bodyHtml: '',
      }));
    }
  }

  @Public()
  @Throttle({ default: { limit: 120, ttl: 60_000 } })
  @Get('account-deletion')
  accountDeletion(@Query('lang') lang: string | undefined, @Res() res: Response) {
    const locale = localeOf(lang);
    const email =
      this.config.get<string>('SUPPORT_EMAIL')?.trim() || 'support@ohara.app';
    this.send(res, 200, renderLegalPage({ locale, ...accountDeletionBody(locale, email) }));
  }

  private send(res: Response, status: number, html: string) {
    res
      .status(status)
      .type('html')
      .setHeader('Cache-Control', 'public, max-age=300')
      .send(html);
  }
}
