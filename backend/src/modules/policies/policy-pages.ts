import { escapeHtml } from '../links/landing-page';

/**
 * Plain web pages for the two links Google Play requires on a store listing:
 * the privacy policy, and a way to ask for an account to be deleted without
 * installing the app. Both must open in a browser with no session, so they
 * are rendered here as HTML rather than left to the app's JSON reader.
 */

/** The small Markdown subset the policy bodies use: `##`, `-`, `**`, paragraphs. */
export function renderPolicyMarkdown(source: string): string {
  const inline = (text: string) =>
    escapeHtml(text).replace(/\*\*(.+?)\*\*/g, '<strong>$1</strong>');
  const html: string[] = [];
  let list: string[] = [];
  let paragraph: string[] = [];
  const flush = () => {
    if (paragraph.length) html.push(`<p>${inline(paragraph.join(' '))}</p>`);
    if (list.length) html.push(`<ul>${list.map((i) => `<li>${inline(i)}</li>`).join('')}</ul>`);
    paragraph = [];
    list = [];
  };
  for (const raw of source.split(/\r?\n/)) {
    const line = raw.trim();
    const heading = /^(#{1,4})\s+(.*)$/.exec(line);
    if (!line) flush();
    else if (heading) {
      flush();
      const level = Math.min(heading[1].length + 1, 4);
      html.push(`<h${level}>${inline(heading[2])}</h${level}>`);
    } else if (/^[-*]\s+/.test(line)) {
      if (paragraph.length) flush();
      list.push(line.replace(/^[-*]\s+/, ''));
    } else {
      if (list.length) flush();
      paragraph.push(line);
    }
  }
  flush();
  return html.join('\n');
}

export interface LegalPageOptions {
  readonly locale: 'ar' | 'en';
  readonly title: string;
  readonly bodyHtml: string;
  readonly footer?: string;
}

export function renderLegalPage(options: LegalPageOptions): string {
  const rtl = options.locale === 'ar';
  const brand = rtl ? 'أوهارا' : 'Ohara';
  return `<!doctype html>
<html lang="${options.locale}" dir="${rtl ? 'rtl' : 'ltr'}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${escapeHtml(options.title)} — ${brand}</title>
<style>
:root{--bg:#fff;--fg:#1f1a1c;--muted:#6b5f64;--accent:#b4475f;--line:#eadfe2}
@media (prefers-color-scheme:dark){:root{--bg:#161214;--fg:#f3ecee;--muted:#b3a5aa;--accent:#e27d93;--line:#2e2629}}
body{margin:0;background:var(--bg);color:var(--fg);font:16px/1.75 system-ui,-apple-system,"Segoe UI",Tahoma,sans-serif}
main{max-width:760px;margin:0 auto;padding:32px 16px 64px}
.brand{color:var(--accent);font-weight:700;text-decoration:none}
h1{font-size:1.75rem;line-height:1.3;margin:12px 0 24px}
h2,h3{margin:28px 0 8px}
ul{padding-inline-start:22px}
a{color:var(--accent)}
footer{margin-top:40px;padding-top:16px;border-top:1px solid var(--line);color:var(--muted);font-size:.9rem}
</style>
</head>
<body><main>
<a class="brand" href="/">${brand}</a>
<h1>${escapeHtml(options.title)}</h1>
${options.bodyHtml}
${options.footer ? `<footer>${options.footer}</footer>` : ''}
</main></body></html>`;
}

export function accountDeletionBody(locale: 'ar' | 'en', supportEmail: string): {
  title: string;
  bodyHtml: string;
} {
  const email = escapeHtml(supportEmail);
  const mail = `<a href="mailto:${email}?subject=${encodeURIComponent(
    locale === 'ar' ? 'طلب حذف حساب أوهارا' : 'Ohara account deletion request',
  )}">${email}</a>`;
  if (locale === 'en') {
    return {
      title: 'Delete your Ohara account',
      bodyHtml: `
<h2>From the app</h2>
<ul><li>Open Ohara and go to <strong>Profile → Settings → Security</strong>.</li>
<li>Choose <strong>Delete account</strong> and confirm.</li></ul>
<h2>Without the app</h2>
<p>Email ${mail} from any address, giving the phone number registered on your account. We will confirm it is yours by a one-time code, then delete the account within 30 days.</p>
<h2>What is deleted, and what is kept</h2>
<ul><li><strong>Deleted:</strong> your profile, phone number, addresses, posts, messages, saved items and device tokens.</li>
<li><strong>Kept:</strong> order, invoice and payment records, which the law requires us to retain; they are kept without your name. Reviews you wrote remain under “Deleted account”.</li></ul>`,
    };
  }
  return {
    title: 'حذف حسابك على أوهارا',
    bodyHtml: `
<h2>من داخل التطبيق</h2>
<ul><li>افتحي أوهارا واذهبي إلى <strong>الملف الشخصي ← الإعدادات ← الأمان</strong>.</li>
<li>اختاري <strong>حذف الحساب</strong> وأكّدي.</li></ul>
<h2>بدون التطبيق</h2>
<p>أرسلي رسالة إلى ${mail} تذكرين فيها رقم الهاتف المسجّل في حسابك. سنتحقق من ملكيتك للحساب برمز لمرة واحدة، ثم نحذفه خلال 30 يومًا.</p>
<h2>ما الذي يُحذف وما الذي يُحتفظ به</h2>
<ul><li><strong>يُحذف:</strong> ملفك الشخصي، رقم هاتفك، عناوينك، منشوراتك، رسائلك، المحفوظات، ورموز الإشعارات لأجهزتك.</li>
<li><strong>يُحتفظ به:</strong> سجلات الطلبات والفواتير والمدفوعات التي يُلزمنا القانون بالاحتفاظ بها، وتبقى بلا اسمك. والتقييمات التي كتبتِها تبقى باسم «حساب محذوف».</li></ul>`,
  };
}
