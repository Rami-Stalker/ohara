import { randomBytes } from 'node:crypto';

/**
 * «اشتري مع صديقاتك» — a team price, as arithmetic.
 *
 * A boutique offers a lower price to a team of N buyers. One woman starts a
 * team and shares it; when N have joined within the window, each of them may
 * buy at the team price for a while. Nobody pays until the team is complete,
 * so a team that does not fill costs nobody anything and needs no refund.
 */

export const TEAM_SIZES = [2, 3, 4, 5] as const;
/** How long a team has to fill. */
export const DEFAULT_TEAM_WINDOW_HOURS = 24;
/** How long the unlocked price is hers once the team is complete. */
export const UNLOCK_HOURS = 48;
/** The team price must be a real saving: at least this percent off. */
export const MIN_TEAM_DISCOUNT_PCT = 5;

export function newTeamCode(): string {
  return randomBytes(6).toString('base64url');
}

export function isTeamCode(value: string): boolean {
  return /^[A-Za-z0-9_-]{6,16}$/.test(value);
}

/** Whole percent the team price saves on the regular one. */
export function discountPercent(regular: number, team: number): number {
  if (regular <= 0 || team >= regular) return 0;
  return Math.round(((regular - team) / regular) * 100);
}

export interface TeamTerms {
  readonly teamPrice: number;
  readonly teamSize: number;
}

/** Whether a seller's terms make sense against the regular price. */
export function validTerms(regular: number, terms: TeamTerms): string | null {
  if (!(TEAM_SIZES as readonly number[]).includes(terms.teamSize)) {
    return 'حجم الفريق من 2 لـ 5';
  }
  if (!(terms.teamPrice > 0)) return 'سعر الفريق لازم يكون أكبر من صفر';
  if (discountPercent(regular, terms.teamPrice) < MIN_TEAM_DISCOUNT_PCT) {
    return `سعر الفريق لازم يكون أقل من السعر العادي بـ ${MIN_TEAM_DISCOUNT_PCT}% على الأقل`;
  }
  return null;
}

export type TeamState = 'OPEN' | 'COMPLETE' | 'EXPIRED';

/** What joining would do, decided before anything is written. */
export function joinOutcome(team: {
  status: TeamState;
  expiresAt: Date;
  size: number;
  members: number;
  alreadyMember: boolean;
}, now: Date): 'joined' | 'completes' | 'already' | 'full' | 'expired' {
  if (team.alreadyMember) return 'already';
  if (team.status === 'EXPIRED' || team.expiresAt.getTime() <= now.getTime()) {
    return 'expired';
  }
  if (team.status === 'COMPLETE' || team.members >= team.size) return 'full';
  return team.members + 1 >= team.size ? 'completes' : 'joined';
}
