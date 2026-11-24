import {
  INestApplication,
  VERSION_NEUTRAL,
  VersioningType,
} from '@nestjs/common';

/**
 * API versioning.
 *
 * **Why now.** Until this existed every route lived at the root, so the first
 * breaking change to any response would have broken every copy of the app
 * already on a phone, all at once and with no way to serve the old shape to
 * the old app. That is survivable before the first public release and not
 * after it.
 *
 * **How.** URI versioning: `/v1/products`. Every route is served at **both**
 * its versioned path and its bare one. The bare path is what every build
 * shipped before versioning calls, so it must keep answering exactly as it
 * did; new builds call `/v1`. The two are the same handler today.
 *
 * **Changing a response later** means adding a `@Version('2')` handler beside
 * the existing one. `/v2/...` gets the new shape; `/v1/...` and the bare path
 * keep the old. Nothing is ever changed in place under a version that has
 * shipped. The policy — when a version may be retired, and how — is in
 * `docs/BACKEND_API.md`.
 *
 * **What is not versioned:** stored media URLs (mounted outside the API, see
 * `main.ts`), and the WebSocket gateway, which has its own path.
 */
export const CURRENT_API_VERSION = '1';

export function enableApiVersioning(app: INestApplication): void {
  app.enableVersioning({
    type: VersioningType.URI,
    prefix: 'v',
    // Neutral first: the bare path is the contract every installed build
    // already depends on.
    defaultVersion: [VERSION_NEUTRAL, CURRENT_API_VERSION],
  });
}

/** `/v1`, `/v2`, … at the head of a path. */
const VERSION_SEGMENT = /^\/v(\d+)(?=\/|$)/;

/**
 * A request path as the code that reasons about routes means it: no query,
 * no global API prefix, no version segment. `/api/v1/seller/orders?x=1` and
 * `/seller/orders` are the same route.
 *
 * **Use this wherever a path decides anything.** Team permissions, the
 * routes that must carry an idempotency key, which actions the shop log
 * records, how the admin audit files an action — all of them match plain
 * route paths. Fed `/v1/...` unchanged, the permission check denied every
 * shop team member, the idempotency requirement could be skipped by
 * calling the versioned path, and both audit trails filed or dropped actions
 * wrongly.
 */
export function canonicalPath(
  path: string,
  apiPrefix: string = process.env.API_PREFIX ?? '',
): string {
  let clean = path.split('?')[0] || '/';
  const prefix = apiPrefix.trim().replace(/^\/+|\/+$/g, '');
  if (prefix) {
    const lead = `/${prefix}`;
    if (clean === lead || clean.startsWith(`${lead}/`)) {
      clean = clean.slice(lead.length) || '/';
    }
  }
  clean = clean.replace(VERSION_SEGMENT, '') || '/';
  return clean;
}

/**
 * Which API version a request asked for: `'1'`, `'2'`, …, or `null` for the
 * bare path. Recorded with every request, so the share of traffic still on
 * unversioned paths — the builds shipped before versioning — can be watched
 * falling before anything about them is retired.
 */
export function requestedApiVersion(
  path: string,
  apiPrefix: string = process.env.API_PREFIX ?? '',
): string | null {
  let clean = path.split('?')[0] || '/';
  const prefix = apiPrefix.trim().replace(/^\/+|\/+$/g, '');
  if (prefix && (clean === `/${prefix}` || clean.startsWith(`/${prefix}/`))) {
    clean = clean.slice(prefix.length + 1) || '/';
  }
  return VERSION_SEGMENT.exec(clean)?.[1] ?? null;
}

/** Every version a client may name today. */
export const SUPPORTED_API_VERSIONS: readonly string[] = [CURRENT_API_VERSION];

const traffic = new Map<string, number>();
const countingSince = new Date();

/**
 * Counts one API call against the version it asked for — called by
 * `ApiVersionInterceptor`, so only requests that reached a handler count.
 *
 * In memory, per process: the platform runs one instance by decision (see
 * `docs/DEPLOYMENT.md`), so this is the platform's count since the last
 * restart. It answers the one question retiring the bare paths depends on —
 * is anything still calling them — without an access log the platform does
 * not otherwise keep.
 */
export function recordApiVersion(version: string | null): void {
  const key = version === null ? 'unversioned' : `v${version}`;
  traffic.set(key, (traffic.get(key) ?? 0) + 1);
}

export function apiVersionTraffic(): {
  since: string;
  requests: Record<string, number>;
} {
  return {
    since: countingSince.toISOString(),
    requests: Object.fromEntries(
      [...traffic.entries()].sort(([a], [b]) => a.localeCompare(b)),
    ),
  };
}
