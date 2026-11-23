import {
  Controller,
  Get,
  NotFoundException,
  Param,
  Query,
  Req,
  Res,
} from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import type { Request, Response } from "express";
import { Public } from "../../common/decorators/public.decorator";
import { PoliciesService } from "../policies/policies.service";
import { renderMessagePage } from "./landing-page";
import { LegalLocale, renderDeletionPage, renderLegalPage } from "./legal-page";

/**
 * The two web pages a Google Play listing must link to.
 *
 * - `/legal/:slug` — any published policy, as HTML. `/legal/privacy` is the
 *   listing's Privacy Policy URL; `/privacy` is a short alias for it.
 * - `/delete-account` — the listing's "Delete account URL".
 *
 * Arabic by default, English with `?lang=en`. Rendered from the policy centre,
 * so whatever an administrator publishes is what the store link shows.
 */
@Controller()
export class LegalController {
  constructor(
    private readonly policies: PoliciesService,
    private readonly config: ConfigService,
  ) {}

  @Public()
  @Get("privacy")
  privacy(
    @Query("lang") lang: string | undefined,
    @Req() req: Request,
    @Res() res: Response,
  ) {
    return this.policy("privacy", lang, req, res);
  }

  @Public()
  @Get("legal/:slug")
  async policy(
    @Param("slug") slug: string,
    @Query("lang") lang: string | undefined,
    @Req() req: Request,
    @Res() res: Response,
  ): Promise<void> {
    const locale = localeOf(lang);
    const origin = this.originFor(req);
    const path = `/legal/${encodeURIComponent(slug)}`;

    let document: Awaited<ReturnType<PoliciesService["document"]>>;
    try {
      document = await this.policies.document(slug, locale);
    } catch (error) {
      if (!(error instanceof NotFoundException)) throw error;
      this.headers(res);
      res.status(404).send(
        renderMessagePage({
          canonicalUrl: `${origin}${path}`,
          headline: "الصفحة غير موجودة",
          detail: "لا توجد سياسة منشورة بهذا الاسم.",
          cta: null,
        }),
      );
      return;
    }

    this.headers(res);
    res.status(200).send(
      renderLegalPage({
        canonicalUrl: `${origin}${path}${locale === "en" ? "?lang=en" : ""}`,
        alternateUrl: `${path}${locale === "en" ? "" : "?lang=en"}`,
        locale: document.locale === "en" ? "en" : "ar",
        title: document.title,
        summary: document.summary ?? "",
        body: document.body,
        version: document.version,
        effectiveAt: document.effective_at,
      }),
    );
  }

  @Public()
  @Get("delete-account")
  deleteAccount(
    @Query("lang") lang: string | undefined,
    @Req() req: Request,
    @Res() res: Response,
  ) {
    const locale = localeOf(lang);
    const origin = this.originFor(req);
    const suffix = locale === "en" ? "?lang=en" : "";
    this.headers(res);
    res.status(200).send(
      renderDeletionPage({
        canonicalUrl: `${origin}/delete-account${suffix}`,
        alternateUrl: `/delete-account${locale === "en" ? "" : "?lang=en"}`,
        privacyUrl: `/legal/privacy${suffix}`,
        locale,
        supportEmail: this.config.get<string>("links.supportEmail") || null,
      }),
    );
  }

  private headers(res: Response): void {
    res.type("text/html; charset=utf-8");
    res.setHeader(
      "Content-Security-Policy",
      [
        "default-src 'none'",
        "img-src https: data:",
        "style-src 'unsafe-inline'",
        "script-src 'none'",
        "base-uri 'none'",
        "form-action 'none'",
        "frame-ancestors 'none'",
      ].join("; "),
    );
    res.setHeader("Cache-Control", "public, max-age=300, s-maxage=300");
    res.setHeader("X-Content-Type-Options", "nosniff");
    res.setHeader("Cross-Origin-Resource-Policy", "cross-origin");
  }

  private originFor(req: Request): string {
    const configured = (
      this.config.get<string>("links.publicOrigin") ?? ""
    ).replace(/\/+$/, "");
    if (configured) return configured;
    return `${req.protocol}://${req.get("host") ?? "localhost"}`;
  }
}

function localeOf(lang: string | undefined): LegalLocale {
  return lang?.toLowerCase().startsWith("en") ? "en" : "ar";
}
