// Fixed sign-in codes for named accounts. Run where the API runs: it needs
// DATABASE_URL and the API's OTP pepper.
//
//   node scripts/fixed-login.mjs add 30 +9639... +9639...
//       testers: creates a missing customer account, sets a new code and
//       password, and prints them once
//   node scripts/fixed-login.mjs admin 90 +9639...   existing admin, code only (also needs the bound phone and the authenticator)
//   node scripts/fixed-login.mjs off +9639...        stops a code
//   node scripts/fixed-login.mjs list
import { createHmac, randomInt } from 'node:crypto';
import { PrismaClient } from '@prisma/client';
import argon2 from 'argon2';

const ADMIN_MAX_DAYS = 90;
const MAX_DAYS = 180;
const PLAIN_ROLES = ['CUSTOMER', 'SELLER'];
const [command, ...args] = process.argv.slice(2);
const prisma = new PrismaClient();
const pepper = process.env.OTP_PEPPER;

function fail(message) {
  throw new Error(message);
}

function checkPhones(phones) {
  if (phones.length === 0) fail('no numbers given');
  for (const p of phones) {
    if (!/^\+\d{8,15}$/.test(p)) fail(`not an E.164 number: ${p}`);
  }
}

function newPassword() {
  const sets = ['ABCDEFGHJKLMNPQRSTUVWXYZ', 'abcdefghijkmnpqrstuvwxyz', '23456789', '!@#%+='];
  const all = sets.join('');
  const chars = sets.map((s) => s[randomInt(s.length)]);
  while (chars.length < 14) chars.push(all[randomInt(all.length)]);
  for (let i = chars.length - 1; i > 0; i--) {
    const j = randomInt(i + 1);
    [chars[i], chars[j]] = [chars[j], chars[i]];
  }
  return chars.join('');
}

async function grant(userId, days) {
  const code = String(randomInt(0, 1_000_000)).padStart(6, '0');
  const codeHash = createHmac('sha256', pepper).update(code).digest('hex');
  const expiresAt = new Date(Date.now() + days * 86_400_000);
  await prisma.fixedLoginCode.upsert({
    where: { userId },
    create: { userId, codeHash, expiresAt },
    update: { codeHash, expiresAt, enabled: true },
  });
  return `code ${code}  until ${expiresAt.toISOString()}`;
}

async function addTester(phone, days) {
  const existing = await prisma.user.findUnique({ where: { phone } });
  if (existing && !PLAIN_ROLES.includes(existing.role)) {
    fail(`${phone} is privileged; use the admin command`);
  }
  const password = newPassword();
  const credential = { passwordHash: await argon2.hash(password), passwordSetAt: new Date() };
  const user = existing
    ? await prisma.user.update({ where: { phone }, data: credential })
    : await prisma.user.create({
        data: {
          ...credential,
          phone,
          name: `Tester ${phone.slice(-4)}`,
          username: `tester_${phone.slice(1)}`,
          phoneVerifiedAt: new Date(),
        },
      });
  console.log(`${phone}  password ${password}  ${await grant(user.id, days)}`);
}

async function addAdmin(phone, days) {
  const user = await prisma.user.findUnique({ where: { phone } });
  if (!user || PLAIN_ROLES.includes(user.role)) fail(`${phone} is not an admin account`);
  console.log(`${phone}  ${await grant(user.id, days)}`);
}

async function main() {
  if (command === 'list') {
    const rows = await prisma.fixedLoginCode.findMany({
      include: { user: { select: { phone: true, role: true } } },
    });
    for (const r of rows) {
      const state = r.enabled ? 'on' : 'off';
      console.log(r.user.phone, r.user.role, state, r.expiresAt.toISOString());
    }
    return;
  }
  if (command === 'off') {
    checkPhones(args);
    const { count } = await prisma.fixedLoginCode.updateMany({
      where: { user: { phone: { in: args } } },
      data: { enabled: false },
    });
    console.log(`stopped: ${count}`);
    return;
  }
  if (command !== 'add' && command !== 'admin') fail('use: add | admin | off | list');
  if (!pepper) fail('OTP_PEPPER is not set');
  const [daysRaw, ...phones] = args;
  const days = Number(daysRaw);
  const limit = command === 'admin' ? ADMIN_MAX_DAYS : MAX_DAYS;
  if (!Number.isInteger(days) || days < 1 || days > limit) fail(`days must be 1-${limit}`);
  checkPhones(phones);
  for (const phone of phones) {
    await (command === 'admin' ? addAdmin : addTester)(phone, days);
  }
}

main()
  .catch((e) => {
    console.error(e.message);
    process.exitCode = 1;
  })
  .finally(() => prisma.$disconnect());
