import {
  CanActivate,
  ExecutionContext,
  HttpException,
  Injectable,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { Request } from 'express';

import { canonicalPath } from './api-versioning';

/** Sent by the app on every request: its own version, e.g. `1.0.1`. */
export const APP_VERSION_HEADER = 'x-app-version';
/** `android`, `ios`, `web`, … — which store an update comes from. */
export const APP_PLATFORM_HEADER = 'x-app-platform';

/** HTTP 426. Not in Nest's `HttpStatus` enum. */
export const UPGRADE_REQUIRED_STATUS = 426;

/**
 * `1.0.1` → `[1, 0, 1]`. A build suffix (`+7`) and a pre-release tag (`-rc1`)
 * are ignored: a minimum is set in released versions. Anything else is not a
 * version and yields null.
 */
export function parseAppVersion(raw: string | null | undefined): number[] | null {
  if (!raw) return null;
  const core = raw.trim().split('+')[0].split('-')[0];
  if (!/^\d{1,6}(\.\d{1,6}){0,3}$/.test(core)) return null;
  return core.split('.').map(Number);
}

/** Negative, zero or positive as `a` is older than, equal to or newer than `b`. */
export function compareAppVersions(a: readonly number[], b: readonly number[]): number {
  const length = Math.max(a.length, b.length);
  for (let i = 0; i < length; i += 1) {
    const difference = (a[i] ?? 0) - (b[i] ?? 0);
    if (difference !== 0) return difference;
  }
  return 0;
}

/**
 * Tells a build older than `MIN_APP_VERSION` to update, with HTTP 426 and the
 * store to update from.
 *
 * **The first guard in the chain**, ahead of the rate limiter and of
 * authentication: an outdated build should be told why it cannot work, not
 * given a 401 it would treat as a sign-out or a 429 it would retry.
 *
 * What it deliberately lets through:
 * - **No `MIN_APP_VERSION`** — the default. Nothing is enforced until a
 *   release needs it.
 * - **No `X-App-Version` header.** Every build shipped before this one sends
 *   none, and neither does anything that is not the app. Refusing them would
 *   refuse every phone that has not updated with no way to say why; retiring
 *   the unversioned API paths is the lever for those builds
 *   (`docs/BACKEND_API.md`).
 * - **A header that is not a version** — garbage is not proof of age.
 * - **Health checks** — a load balancer is not an app.
 */
@Injectable()
export class AppVersionGuard implements CanActivate {
  private readonly minimum: number[] | null;
  private readonly minimumLabel: string;
  private readonly storeUrls: Readonly<Record<string, string>>;

  constructor(config: ConfigService) {
    this.minimumLabel = (config.get<string>('appVersion.minimum') ?? '').trim();
    this.minimum = parseAppVersion(this.minimumLabel);
    this.storeUrls = config.get<Record<string, string>>('appVersion.storeUrls') ?? {};
  }

  canActivate(context: ExecutionContext): boolean {
    if (!this.minimum || context.getType() !== 'http') return true;
    const request = context.switchToHttp().getRequest<Request>();
    if (canonicalPath(request.path).startsWith('/health')) return true;

    const sent = parseAppVersion(headerOf(request, APP_VERSION_HEADER));
    if (!sent || compareAppVersions(sent, this.minimum) >= 0) return true;

    const platform = (headerOf(request, APP_PLATFORM_HEADER) ?? '').toLowerCase();
    throw new HttpException(
      {
        // Named here: Nest's status enum has no 426, so the error filter
        // would otherwise title it a bare "Error".
        error: 'Upgrade Required',
        code: 'UPGRADE_REQUIRED',
        message: 'في نسخة أحدث من التطبيق. حدّثيه لتكملي — هالنسخة ما عاد فيها تشتغل.',
        min_version: this.minimumLabel,
        store_url: this.storeUrls[platform] || null,
      },
      UPGRADE_REQUIRED_STATUS,
    );
  }
}

function headerOf(request: Request, name: string): string | null {
  const raw = request.headers[name];
  const value = Array.isArray(raw) ? raw[0] : raw;
  return value ?? null;
}
