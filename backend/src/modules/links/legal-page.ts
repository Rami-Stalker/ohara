import { BRAND, FAVICON, escapeHtml, styles } from "./landing-page";

/**
 * The public, browser-readable copies of the policies — and the account
 * deletion page.
 *
 * Google Play will not publish an app with accounts unless its listing links
 * two ordinary web pages: a privacy policy, and a place where a user can ask
 * for her account and data to be deleted *without* reinstalling the app. The
 * policies already exist (the policy centre owns them, versioned, in the
 * database) but were only ever served as JSON to the app. These pages render
 * the same published version as HTML, so a change an administrator publishes
 * appears on the store-linked page too, with no second copy to keep in step.
 */

export type LegalLocale = "ar" | "en";

export interface LegalPageOptions {
  canonicalUrl: string;
  locale: LegalLocale;
  title: string;
  summary: string;
  /** The policy body, in the small Markdown subset `policy-content.ts` uses. */
  body: string;
  version: number;
  effectiveAt: string | null;
  /** Link to the same page in the other language. */
  alternateUrl: string;
}

export function renderLegalPage(options: LegalPageOptions): string {
  const ar = options.locale === "ar";
  const effective = options.effectiveAt
    ? options.effectiveAt.slice(0, 10)
    : null;
  const meta = ar
    ? `النسخة ${options.version}${effective ? ` — سارية منذ ${effective}` : ""}`
    : `Version ${options.version}${effective ? ` — effective ${effective}` : ""}`;
  return shell({
    locale: options.locale,
    canonicalUrl: options.canonicalUrl,
    title: options.title,
    description: options.summary,
    content: `
      <p class="label">${escapeHtml(meta)}</p>
      <h1>${escapeHtml(options.title)}</h1>
      <p class="lead">${escapeHtml(options.summary)}</p>
      <div class="prose">${markdownToHtml(options.body)}</div>
      <p class="switch"><a href="${escapeHtml(options.alternateUrl)}">${ar ? "English" : "العربية"}</a></p>`,
  });
}

export interface DeletionPageOptions {
  canonicalUrl: string;
  locale: LegalLocale;
  supportEmail: string | null;
  privacyUrl: string;
  alternateUrl: string;
}

/**
 * How to delete an Ohara account — the page Play's "Delete account URL" field
 * points at.
 *
 * What it says must match what `AccountDeletionService` actually does: the
 * account is emptied immediately, records the law requires (orders, invoices,
 * payments) are kept without her name, reviews stay as «حساب محذوف».
 */
export function renderDeletionPage(options: DeletionPageOptions): string {
  const email = options.supportEmail;
  const mailto = email
    ? `mailto:${encodeURIComponent(email)}?subject=${encodeURIComponent(
        options.locale === "ar"
          ? "طلب حذف حساب أوهارا"
          : "Ohara account deletion request",
      )}`
    : null;

  const content =
    options.locale === "ar"
      ? `
      <p class="label">أوهارا</p>
      <h1>حذف حسابك وبياناتك</h1>
      <p class="lead">يمكنك حذف حسابك في أوهارا في أي وقت، مجاناً ومن دون الحاجة لمراسلة أحد.</p>
      <div class="prose">
        <h2>من داخل التطبيق</h2>
        <ol>
          <li>افتحي تطبيق أوهارا وسجّلي الدخول.</li>
          <li>اذهبي إلى تبويب «أنا» ثم «الخصوصية والأمان».</li>
          <li>اضغطي «احذفي الحساب» وأكّدي.</li>
        </ol>
        <p>إذا كان لديك طلب لم يُسلَّم بعد، أو رصيد في المحفظة، أو أرباح لم تُصرف، أو موعد قادم، يطلب منك التطبيق إنهاءه أولاً حتى لا يضيع مالك أو مال غيرك.</p>
        ${
          mailto
            ? `<h2>إذا لم تعودي تستطيعين فتح التطبيق</h2>
        <p>راسلينا على <a href="${escapeHtml(mailto)}">${escapeHtml(email!)}</a> من رقم الهاتف أو البريد المسجّل في حسابك، واكتبي «طلب حذف حساب». نتحقّق من أنّ الحساب لك ثم نحذفه خلال 30 يوماً ونؤكّد لك ذلك.</p>`
            : ""
        }
        <h2>ما الذي يُحذف</h2>
        <ul>
          <li>اسمك ورقم هاتفك وبريدك وصورتك وكلمة المرور.</li>
          <li>عناوينك وطرق الدفع المحفوظة وسلّتك وقوائم الأمنيات والمفضّلة وسجل البحث.</li>
          <li>متابعاتك وإشعاراتك ومحادثاتك مع المساعدة الذكية.</li>
          <li>منشوراتك وتعليقاتك وقصصك.</li>
        </ul>
        <p>الحذف فوري ولا يمكن التراجع عنه، ويصبح رقمك متاحاً لإنشاء حساب جديد.</p>
        <h2>ما الذي يُحتفظ به، ولماذا</h2>
        <ul>
          <li>الطلبات والفواتير وسجلات الدفع والعمولات تبقى <strong>بلا اسمك</strong>، لأنّ القانون والمحاسبة يُلزماننا بالاحتفاظ بها.</li>
          <li>التقييمات التي كتبتِها تبقى باسم «حساب محذوف».</li>
        </ul>
        <p>التفاصيل الكاملة في <a href="${escapeHtml(options.privacyUrl)}">سياسة الخصوصية</a>.</p>
      </div>
      <p class="switch"><a href="${escapeHtml(options.alternateUrl)}">English</a></p>`
      : `
      <p class="label">Ohara</p>
      <h1>Delete your account and data</h1>
      <p class="lead">You can delete your Ohara account at any time, free of charge, without having to contact anyone.</p>
      <div class="prose">
        <h2>In the app</h2>
        <ol>
          <li>Open the Ohara app and sign in.</li>
          <li>Go to the “Me” tab, then “Privacy &amp; security”.</li>
          <li>Tap “Delete account” and confirm.</li>
        </ol>
        <p>If you have an order not yet delivered, a wallet balance, unpaid earnings or an upcoming appointment, the app asks you to settle it first so no one's money is lost.</p>
        ${
          mailto
            ? `<h2>If you can no longer open the app</h2>
        <p>Email <a href="${escapeHtml(mailto)}">${escapeHtml(email!)}</a> from the phone number or email on your account with the subject “Account deletion request”. We verify the account is yours, delete it within 30 days and confirm to you.</p>`
            : ""
        }
        <h2>What is deleted</h2>
        <ul>
          <li>Your name, phone number, email, photo and password.</li>
          <li>Your addresses, saved payment methods, basket, wishlists, favourites and search history.</li>
          <li>Your follows, notifications and AI stylist conversations.</li>
          <li>Your posts, comments and stories.</li>
        </ul>
        <p>Deletion is immediate and cannot be undone; your number becomes free to register a new account.</p>
        <h2>What is kept, and why</h2>
        <ul>
          <li>Orders, invoices, payment and commission records are kept <strong>without your name</strong>, because law and accounting require us to keep them.</li>
          <li>Reviews you wrote remain, shown as “Deleted account”.</li>
        </ul>
        <p>Full details are in the <a href="${escapeHtml(options.privacyUrl)}">Privacy Policy</a>.</p>
      </div>
      <p class="switch"><a href="${escapeHtml(options.alternateUrl)}">العربية</a></p>`;

  return shell({
    locale: options.locale,
    canonicalUrl: options.canonicalUrl,
    title: options.locale === "ar" ? "حذف الحساب" : "Delete your account",
    description:
      options.locale === "ar"
        ? "كيف تحذفين حسابك في أوهارا، وما الذي يُحذف وما الذي يُحتفظ به."
        : "How to delete your Ohara account, what is deleted and what is kept.",
    content,
  });
}

function shell(page: {
  locale: LegalLocale;
  canonicalUrl: string;
  title: string;
  description: string;
  content: string;
}): string {
  const ar = page.locale === "ar";
  return `<!doctype html>
<html lang="${page.locale}" dir="${ar ? "rtl" : "ltr"}">
  <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="theme-color" content="${BRAND.rose}">
    <link rel="icon" href="${FAVICON}">
    <title>${escapeHtml(page.title)} — ${ar ? "أوهارا" : "Ohara"}</title>
    <meta name="description" content="${escapeHtml(page.description)}">
    <meta name="robots" content="index, follow">
    <link rel="canonical" href="${escapeHtml(page.canonicalUrl)}">
    <style>${styles()}${legalStyles()}</style>
  </head>
  <body>
    <header class="topbar">
      <a class="wordmark" href="/">${ar ? "أوهارا" : "Ohara"}</a>
    </header>
    <main class="card card-legal">
      <div class="detail">${page.content}
      </div>
    </main>
    <footer class="footer">
      <a href="/legal/privacy${ar ? "" : "?lang=en"}">${ar ? "سياسة الخصوصية" : "Privacy Policy"}</a>
      <a href="/legal/customer-terms${ar ? "" : "?lang=en"}">${ar ? "شروط الاستخدام" : "Terms of Use"}</a>
      <a href="/delete-account${ar ? "" : "?lang=en"}">${ar ? "حذف الحساب" : "Delete account"}</a>
    </footer>
  </body>
</html>`;
}

function legalStyles(): string {
  return `
.card-legal { max-width: 760px; }
.lead { margin: 0 0 18px; color: var(--ink-soft); font-size: 16px; line-height: 1.7; }
.prose { line-height: 1.85; font-size: 15px; color: var(--ink); }
.prose h2 { font-size: 19px; margin: 26px 0 8px; color: var(--rose-ink); }
.prose h3 { font-size: 16px; margin: 20px 0 6px; }
.prose p { margin: 0 0 12px; }
.prose ul, .prose ol { margin: 0 0 12px; padding-inline-start: 22px; }
.prose li { margin-bottom: 4px; }
.prose a, .switch a { color: var(--rose-deep); }
.prose table { width: 100%; border-collapse: collapse; margin: 0 0 14px; font-size: 14px; }
.prose th, .prose td { border: 1px solid var(--edge); padding: 8px 10px; text-align: start; vertical-align: top; }
.prose th { background: #FFF5F8; }
.switch { margin: 24px 0 0; font-size: 14px; }
.footer { display: flex; flex-wrap: wrap; gap: 16px; justify-content: center; }
`;
}

/**
 * The Markdown subset the policy documents are written in: `##`/`###`
 * headings, `-` and `1.` lists, pipe tables, `**bold**`, and paragraphs.
 * Everything is escaped first, so a policy edited in the admin console can
 * never inject markup into a public page.
 */
export function markdownToHtml(markdown: string): string {
  const lines = markdown.replace(/\r\n?/g, "\n").split("\n");
  const out: string[] = [];
  let paragraph: string[] = [];
  let list: { tag: "ul" | "ol"; items: string[] } | null = null;
  let table: string[][] | null = null;

  const flushParagraph = () => {
    if (paragraph.length) out.push(`<p>${inline(paragraph.join(" "))}</p>`);
    paragraph = [];
  };
  const flushList = () => {
    if (list) {
      out.push(
        `<${list.tag}>${list.items.map((item) => `<li>${inline(item)}</li>`).join("")}</${list.tag}>`,
      );
    }
    list = null;
  };
  const flushTable = () => {
    if (table && table.length) {
      const [head, ...rows] = table;
      out.push(
        `<table><thead><tr>${head.map((c) => `<th>${inline(c)}</th>`).join("")}</tr></thead><tbody>${rows
          .map(
            (r) => `<tr>${r.map((c) => `<td>${inline(c)}</td>`).join("")}</tr>`,
          )
          .join("")}</tbody></table>`,
      );
    }
    table = null;
  };
  const flushAll = () => {
    flushParagraph();
    flushList();
    flushTable();
  };

  for (const raw of lines) {
    const line = raw.trim();
    if (!line) {
      flushAll();
      continue;
    }
    const heading = /^(#{1,4})\s+(.*)$/.exec(line);
    if (heading) {
      flushAll();
      // A policy's own title is the page's <h1>; its sections start at <h2>.
      const level = Math.min(Math.max(heading[1].length, 2), 4);
      out.push(`<h${level}>${inline(heading[2])}</h${level}>`);
      continue;
    }
    if (line.startsWith("|")) {
      flushParagraph();
      flushList();
      const cells = line
        .replace(/^\|/, "")
        .replace(/\|$/, "")
        .split("|")
        .map((c) => c.trim());
      if (cells.every((c) => /^:?-{3,}:?$/.test(c))) continue;
      table = table ?? [];
      table.push(cells);
      continue;
    }
    const bullet = /^[-*]\s+(.*)$/.exec(line);
    const numbered = /^\d+[.)]\s+(.*)$/.exec(line);
    if (bullet || numbered) {
      flushParagraph();
      flushTable();
      const tag = bullet ? "ul" : "ol";
      if (!list || list.tag !== tag) {
        flushList();
        list = { tag, items: [] };
      }
      list.items.push((bullet ?? numbered)![1]);
      continue;
    }
    flushList();
    flushTable();
    paragraph.push(line);
  }
  flushAll();
  return out.join("\n");
}

function inline(text: string): string {
  return escapeHtml(text).replace(/\*\*(.+?)\*\*/g, "<strong>$1</strong>");
}
