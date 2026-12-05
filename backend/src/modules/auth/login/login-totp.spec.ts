import assert from 'node:assert/strict';
import test from 'node:test';
import { HttpException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { JwtService } from '@nestjs/jwt';
import { User, UserRole } from '@prisma/client';

import { AuthService } from '../auth.service';
import { LoginTotpTicketService } from './login-totp-ticket.service';
import { RegistrationTicketService } from './registration-ticket.service';

/**
 * Staff accounts sign in with the phone code *and* the authenticator, and
 * only from the one phone the account is bound to.
 *
 * The service is assembled by hand with only the collaborators these paths
 * touch, so what is tested is the gate itself: who is stopped, what stops
 * them, and that a wrong authenticator code counts toward the lock.
 */
const jwt = new JwtService({});

function tickets(nodeEnv = 'test') {
  return new LoginTotpTicketService(
    jwt,
    new ConfigService({ nodeEnv, jwt: { accessSecret: 'spec-secret' } }),
  );
}

function account(role: UserRole, extra: Partial<User> = {}): User {
  return {
    id: `u-${role}`,
    phone: '+963911111111',
    role,
    disabledAt: null,
    lockedUntil: null,
    failedLoginCount: 0,
    staffDeviceKeyId: null,
    ...extra,
  } as User;
}

interface Harness {
  service: AuthService;
  opened: string[];
  failed: string[];
  bound: string[];
  signedOut: string[];
}

function harness(
  user: User,
  opts: { enrolled?: boolean; goodCode?: string; nodeEnv?: string } = {},
): Harness {
  const opened: string[] = [];
  const failed: string[] = [];
  const bound: string[] = [];
  const signedOut: string[] = [];
  const service = Object.create(AuthService.prototype) as AuthService;
  Object.assign(service, {
    users: { findByPhone: async () => user },
    prisma: {
      user: {
        findUnique: async () => user,
        update: async ({ data }: { data: { staffDeviceKeyId?: string } }) => {
          if (data.staffDeviceKeyId) bound.push(data.staffDeviceKeyId);
          return user;
        },
      },
      securityEvent: { create: async () => undefined },
    },
    tokens: {
      revokeAll: async (id: string) => {
        signedOut.push(id);
      },
    },
    audit: { record: async () => undefined },
    totp: {
      isConfirmed: async () => opts.enrolled ?? true,
      verify: async (_: string, code: string) =>
        code === (opts.goodCode ?? '123456'),
    },
    loginTotpTickets: tickets(opts.nodeEnv),
    recordLoginAttempt: async () => undefined,
    handleFailedLogin: async (u: User) => {
      failed.push(u.id);
    },
    openCodeSession: async (u: User) => {
      opened.push(u.id);
      return { status: 'authenticated', user: { id: u.id } };
    },
  });
  return { service, opened, failed, bound, signedOut };
}

const finish = (h: Harness, key: string | undefined = 'key-1') =>
  (
    h.service as unknown as {
      finishOtpLogin(
        dto: object,
        ctx: object,
        key?: string,
      ): Promise<Record<string, unknown>>;
    }
  ).finishOtpLogin({ phone: '+963911111111' }, {}, key);

const complete = (h: Harness, ticket: string, code: string, key = 'key-1') =>
  h.service.completeTotpLogin({ totp_ticket: ticket, code }, {}, key);

async function refusal(promise: Promise<unknown>): Promise<string> {
  try {
    await promise;
  } catch (error) {
    assert.ok(error instanceof HttpException);
    return (error.getResponse() as { code: string }).code;
  }
  assert.fail('expected a refusal');
}

test('a shopper signs in on the phone code alone', async () => {
  const h = harness(account(UserRole.CUSTOMER));
  const result = await finish(h);
  assert.equal(result.status, 'authenticated');
  assert.deepEqual(h.opened, ['u-CUSTOMER']);
});

test('staff are asked for the authenticator and get no session yet', async () => {
  for (const role of [UserRole.SUPER_ADMIN, UserRole.ADMIN, UserRole.SUPPORT]) {
    const h = harness(account(role));
    const result = await finish(h);
    assert.equal(result.status, 'totp_required', role);
    assert.equal(typeof result.totp_ticket, 'string');
    assert.equal(result.expires_in, 300);
    assert.deepEqual(h.opened, [], role);
  }
});

test('the authenticator code completes it; a wrong one counts toward the lock', async () => {
  const user = account(UserRole.SUPER_ADMIN);
  const h = harness(user);
  const { totp_ticket } = (await finish(h)) as { totp_ticket: string };

  assert.equal(await refusal(complete(h, totp_ticket, '000000')), 'INVALID_TOTP');
  assert.deepEqual(h.failed, [user.id]);
  assert.deepEqual(h.opened, []);

  const result = await complete(h, totp_ticket, '123456');
  assert.equal((result as { status: string }).status, 'authenticated');
  assert.deepEqual(h.opened, [user.id]);
});

test('only a login ticket opens the authenticator step', async () => {
  const h = harness(account(UserRole.SUPER_ADMIN));
  const registration = new RegistrationTicketService(
    jwt,
    new ConfigService({ jwt: { accessSecret: 'spec-secret' } }),
  );
  const { registration_ticket } = await registration.issue({
    phone: '+963911111111',
    otp_request_id: '',
  });
  for (const ticket of [registration_ticket, 'not-a-ticket-at-all']) {
    assert.equal(
      await refusal(complete(h, ticket, '123456')),
      'TOTP_TICKET_INVALID',
    );
  }
  assert.deepEqual(h.opened, []);
});

test('a locked or disabled account is refused before the code is checked', async () => {
  const locked = harness(
    account(UserRole.ADMIN, { lockedUntil: new Date(Date.now() + 60_000) }),
  );
  const { totp_ticket } = await tickets().issue('u-ADMIN');
  assert.equal(
    await refusal(complete(locked, totp_ticket, '123456')),
    'TOO_MANY_ATTEMPTS',
  );
  const disabled = harness(account(UserRole.ADMIN, { disabledAt: new Date() }));
  assert.equal(
    await refusal(complete(disabled, totp_ticket, '123456')),
    'ACCOUNT_SUSPENDED',
  );
  assert.deepEqual([...locked.opened, ...disabled.opened], []);
});

test('staff without an authenticator: refused in production, let through elsewhere', async () => {
  const prod = harness(account(UserRole.SUPER_ADMIN), {
    enrolled: false,
    nodeEnv: 'production',
  });
  assert.equal(await refusal(finish(prod)), 'TOTP_NOT_ENROLLED');
  assert.deepEqual(prod.opened, []);

  const dev = harness(account(UserRole.SUPER_ADMIN), { enrolled: false });
  assert.equal((await finish(dev)).status, 'authenticated');
});

test('the first full sign-in binds the phone and signs everything else out', async () => {
  const user = account(UserRole.SUPER_ADMIN);
  const h = harness(user);
  const { totp_ticket } = (await finish(h)) as { totp_ticket: string };
  await complete(h, totp_ticket, '123456');
  assert.deepEqual(h.bound, ['key-1']);
  assert.deepEqual(h.signedOut, [user.id]);
});

test('a bound account is refused from any other phone, before the authenticator', async () => {
  const h = harness(
    account(UserRole.SUPER_ADMIN, { staffDeviceKeyId: 'key-1' }),
  );
  assert.equal(await refusal(finish(h, 'key-2')), 'STAFF_DEVICE_MISMATCH');

  const { totp_ticket } = await tickets().issue('u-SUPER_ADMIN');
  assert.equal(
    await refusal(complete(h, totp_ticket, '123456', 'key-2')),
    'STAFF_DEVICE_MISMATCH',
  );
  // Refused before the code was tried: no lock strike, no session, no rebind.
  assert.deepEqual([...h.failed, ...h.opened, ...h.bound], []);

  assert.equal((await finish(h, 'key-1')).status, 'totp_required');
});

test('a staff sign-in with no device proof is refused', async () => {
  const h = harness(account(UserRole.ADMIN));
  assert.equal(await refusal(finish(h, '')), 'STAFF_DEVICE_REQUIRED');
});
