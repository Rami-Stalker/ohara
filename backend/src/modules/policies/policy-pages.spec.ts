import assert from 'node:assert/strict';
import { describe, it } from 'node:test';

import { accountDeletionBody, renderLegalPage, renderPolicyMarkdown } from './policy-pages';

describe('policy pages', () => {
  it('renders the policy markdown subset and escapes html', () => {
    const html = renderPolicyMarkdown('## Title\n\n- **bold** <b>x</b>\n- two\n\nline one\nline two');
    assert.equal(
      html,
      '<h3>Title</h3>\n<ul><li><strong>bold</strong> &lt;b&gt;x&lt;/b&gt;</li><li>two</li></ul>\n<p>line one line two</p>',
    );
  });

  it('renders an rtl arabic deletion page with a mailto link', () => {
    const page = renderLegalPage({ locale: 'ar', ...accountDeletionBody('ar', 'help@ohara.app') });
    assert.ok(page.includes('dir="rtl"'));
    assert.ok(page.includes('mailto:help@ohara.app'));
    assert.ok(page.includes('حذف حسابك'));
  });

  it('renders the english variant ltr', () => {
    const page = renderLegalPage({ locale: 'en', ...accountDeletionBody('en', 'help@ohara.app') });
    assert.ok(page.includes('dir="ltr"'));
    assert.ok(page.includes('Delete your Ohara account'));
  });
});
