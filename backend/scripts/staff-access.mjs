// Staff sign-in, kept in order from the server side. Run where the API's
// secrets are: it needs DATABASE_URL, and TOTP_ENC_KEY for `authenticator`.
//
//   node scripts/staff-access.mjs status +9639...
//       which phone the account is bound to, and whether it has an authenticator
//   node scripts/staff-access.mjs unbind +9639...
//       new phone, or the app was reinstalled: the next full sign-in binds the
//       phone it comes from. Signs every session out.
//   node scripts/staff-access.mjs authenticator +9639...
//       the authenticator app was lost: replaces it and prints the new key once,
//       for Google Authenticator → + → "Enter a setup key". Signs every
//       session out.
import { createCipheriv, createHash, randomBytes } from 'node:crypto';
import { PrismaClient } from '@prisma/client';

const PLAIN_ROLES = ['CUSTOMER', 'SELLER'];
const [command, phone] = process.argv.slice(2);
const prisma = new PrismaClient();

function fail(message) {
  throw new Error(message);
}

const BASE32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
function base32(bytes) {
  let bits = 0;
  let value = 0;
  let out = '';
  for (const byte of bytes) {
    value = (value << 8) | byte;
    bits += 8;
    while (bits >= 5) {
      out += BASE32[(value >>> (bits - 5)) & 31];
      bits -= 5;
    }
  }
  if (bits > 0) out += BASE32[(value << (5 - bits)) & 31];
  return out;
}

/** The same sealing as TotpService: AES-256-GCM under sha256(TOTP_ENC_KEY). */
function seal(secret) {
  const key = createHash('sha256').update(process.env.TOTP_ENC_KEY).digest();
  const iv = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', key, iv);
  const body = Buffer.concat([cipher.update(secret, 'utf8'), cipher.final()]);
  return [iv, body, cipher.getAuthTag()].map((b) => b.toString('base64url')).join('.');
}

async function signOutEverywhere(userId) {
  const now = new Date();
  await prisma.$transaction([
    prisma.refreshToken.updateMany({
      where: { userId, revokedAt: null },
      data: { revokedAt: now },
    }),
    prisma.session.updateMany({
      where: { userId, status: 'ACTIVE' },
      data: { status: 'REVOKED', revokedAt: now, revokedReason: 'staff_access_script' },
    }),
  ]);
}

async function main() {
  if (!['status', 'unbind', 'authenticator'].includes(command)) {
    fail('use: status | unbind | authenticator  +9639...');
  }
  if (!/^\+\d{8,15}$/.test(phone ?? '')) fail('give the account’s number, like +9639...');
  const user = await prisma.user.findUnique({
    where: { phone },
    include: { totpCredential: { select: { confirmedAt: true } } },
  });
  if (!user || PLAIN_ROLES.includes(user.role)) fail(`${phone} is not a staff account`);

  if (command === 'status') {
    console.log(`${phone} ${user.role}${user.disabledAt ? ' (disabled)' : ''}`);
    console.log(`  phone bound:   ${user.staffDeviceKeyId ? 'yes' : 'no — the next full sign-in binds it'}`);
    console.log(`  authenticator: ${user.totpCredential?.confirmedAt ? 'yes' : 'NO'}`);
    return;
  }

  if (command === 'unbind') {
    await prisma.user.update({ where: { id: user.id }, data: { staffDeviceKeyId: null } });
    await signOutEverywhere(user.id);
    console.log(`${phone}: unbound and signed out. Sign in on the new phone now.`);
    return;
  }

  if (!process.env.TOTP_ENC_KEY) fail('TOTP_ENC_KEY is not set');
  const secret = base32(randomBytes(20));
  await prisma.totpCredential.upsert({
    where: { userId: user.id },
    create: { userId: user.id, secretEnc: seal(secret), confirmedAt: new Date() },
    update: { secretEnc: seal(secret), confirmedAt: new Date(), lastUsedCounter: null },
  });
  await prisma.user.update({ where: { id: user.id }, data: { mfaEnabled: true } });
  await signOutEverywhere(user.id);
  const label = encodeURIComponent(`Ohara:${phone}`);
  console.log(`${phone}: new authenticator. The old one no longer works.`);
  console.log(`  key:  ${secret}`);
  console.log(`  uri:  otpauth://totp/${label}?secret=${secret}&issuer=Ohara&algorithm=SHA1&digits=6&period=30`);
  console.log('  Google Authenticator → + → Enter a setup key → time based. Shown once.');
}

main()
  .catch((e) => {
    console.error(e.message);
    process.exitCode = 1;
  })
  .finally(() => prisma.$disconnect());
