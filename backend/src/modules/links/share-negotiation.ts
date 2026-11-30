import type { NextFunction, Request, Response } from 'express';

/**
 * Where a shared link and an API route have the same address.
 *
 * A salon is shared as `/salons/<slug>` because that is also the app's own
 * route, so an installed app opens it directly. But `/salons/:id` is *also*
 * the JSON endpoint the app reads a salon from — and the API module is
 * registered before `LinksModule`, so a browser or WhatsApp's crawler
 * following a shared salon link received the raw JSON: no preview card, no
 * "open in the app" page. Rental shops share the same shape.
 *
 * This runs before routing and asks one question: is the caller a person in
 * a browser or a link-preview crawler? If so the request is rewritten to the
 * landing page's private alias (`/l/...`); otherwise — the app, which always
 * sends `Accept: application/json` — it passes through untouched.
 */

/** The shared paths that collide with an API route, and their alias. */
const NEGOTIATED = /^\/(salons|rentals)\/([^/?#]+)\/?$/;

/**
 * Literal segments the API owns under the same prefixes. A request for
 * `/rentals/items` is never a shop whose slug is "items".
 */
const RESERVED = new Set(['categories', 'areas', 'mine', 'items', 'admin', 'media', 'hours', 'closures', 'services', 'reviews']);

/** The preview crawlers that matter here, by user agent. */
const CRAWLERS =
  /facebookexternalhit|facebookcatalog|WhatsApp|Twitterbot|TelegramBot|Slackbot|Discordbot|LinkedInBot|Pinterest|Googlebot|bingbot|Applebot|SkypeUriPreview|vkShare|redditbot|Embedly|Viber|SnapchatPreview|Iframely/i;

export function wantsLandingPage(req: { method: string; headers: Record<string, unknown> }): boolean {
  if (req.method !== 'GET' && req.method !== 'HEAD') return false;
  const agent = String(req.headers['user-agent'] ?? '');
  if (CRAWLERS.test(agent)) return true;
  // A browser ranks text/html above everything; the app asks for JSON. A
  // bare wildcard — curl, a script — keeps the API's answer, which is what it asked
  // for: html has to be preferred *strictly*.
  const accept = String(req.headers.accept ?? '');
  return qualityOf(accept, 'text', 'html') > qualityOf(accept, 'application', 'json');
}

/**
 * The quality an Accept header gives one media type. The most specific
 * matching range wins (exact type, then `type/any`, then the full wildcard),
 * as RFC 9110 ranks them. Zero when nothing matches.
 */
export function qualityOf(accept: string, type: string, subtype: string): number {
  let best = -1;
  let quality = 0;
  for (const part of accept.split(',')) {
    const [range, ...params] = part.trim().toLowerCase().split(';');
    const [t, sub] = range.trim().split('/');
    if (!t || !sub) continue;
    const specificity =
      t === type && sub === subtype ? 2 : t === type && sub === '*' ? 1 : t === '*' && sub === '*' ? 0 : -1;
    if (specificity < 0 || specificity < best) continue;
    const q = params
      .map((param) => param.trim())
      .find((param) => param.startsWith('q='));
    const value = q ? Number.parseFloat(q.slice(2)) : 1;
    best = specificity;
    quality = Number.isFinite(value) ? value : 1;
  }
  return quality;
}

/** The alias a negotiated request is rewritten to, or null to leave it. */
export function landingAliasFor(path: string): string | null {
  const match = NEGOTIATED.exec(path);
  if (!match) return null;
  const [, prefix, segment] = match;
  if (RESERVED.has(segment.toLowerCase())) return null;
  return `/l/${prefix}/${segment}`;
}

export function shareNegotiation(req: Request, _res: Response, next: NextFunction): void {
  const [path, query = ''] = req.url.split('?', 2);
  const alias = landingAliasFor(path);
  if (alias && wantsLandingPage(req)) {
    req.url = query ? `${alias}?${query}` : alias;
  }
  next();
}
