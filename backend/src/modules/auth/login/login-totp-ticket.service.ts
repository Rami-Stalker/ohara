import { Injectable } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { JwtService } from '@nestjs/jwt';

/** Five minutes: time to open the authenticator, not time to leave it lying about. */
const TICKET_TTL_SECONDS = 5 * 60;

const AUDIENCE = 'reem:login-totp';

/**
 * The bridge between "the phone code was right" and "the authenticator code
 * was right", for staff accounts.
 *
 * A staff account signs in with two things: the code for her number and the
 * code from her authenticator app. The first is spent when it is checked, so
 * the proof that it was right is carried to the second request in this signed
 * ticket. It names an account and nothing else; on its own it opens nothing,
 * because the second step still needs a fresh authenticator code, and the
 * authenticator refuses a code it has already accepted.
 */
@Injectable()
export class LoginTotpTicketService {
  private readonly secret: string;
  private readonly production: boolean;

  constructor(
    private readonly jwt: JwtService,
    config: ConfigService,
  ) {
    this.secret = config.get<string>('jwt.accessSecret') as string;
    this.production = config.get<string>('nodeEnv') === 'production';
  }

  /**
   * Whether a staff account with no confirmed authenticator is refused.
   *
   * Yes in production, which also refuses to boot with one (see
   * `PrivilegedMfaInvariant`). Elsewhere it is let through, so a seeded
   * development database stays usable without enrolling every demo account.
   */
  get enforcesEnrolment(): boolean {
    return this.production;
  }

  async issue(userId: string): Promise<{
    totp_ticket: string;
    expires_in: number;
  }> {
    const totp_ticket = await this.jwt.signAsync(
      { sub: userId },
      {
        secret: this.secret,
        audience: AUDIENCE,
        expiresIn: TICKET_TTL_SECONDS,
      },
    );
    return { totp_ticket, expires_in: TICKET_TTL_SECONDS };
  }

  /** The account the ticket names, or null for any kind of bad ticket. */
  async verify(ticket: string): Promise<string | null> {
    try {
      const payload = await this.jwt.verifyAsync<{ sub?: unknown }>(ticket, {
        secret: this.secret,
        audience: AUDIENCE,
      });
      return typeof payload.sub === 'string' && payload.sub.length > 0
        ? payload.sub
        : null;
    } catch {
      return null;
    }
  }
}
