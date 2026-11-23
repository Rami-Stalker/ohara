import assert from "node:assert/strict";
import test from "node:test";
import { POLICY_SEED } from "../policies/policy-content";
import {
  markdownToHtml,
  renderDeletionPage,
  renderLegalPage,
} from "./legal-page";

test("markdown subset: headings, lists, tables, bold", () => {
  const html = markdownToHtml(
    [
      "## Section",
      "A paragraph with **bold**.",
      "",
      "- one",
      "- two",
      "",
      "1. first",
      "2. second",
      "",
      "| A | B |",
      "| --- | --- |",
      "| x | y |",
    ].join("\n"),
  );
  assert.match(html, /<h2>Section<\/h2>/);
  assert.match(html, /<p>A paragraph with <strong>bold<\/strong>\.<\/p>/);
  assert.match(html, /<ul><li>one<\/li><li>two<\/li><\/ul>/);
  assert.match(html, /<ol><li>first<\/li><li>second<\/li><\/ol>/);
  assert.match(
    html,
    /<table><thead><tr><th>A<\/th><th>B<\/th><\/tr><\/thead><tbody><tr><td>x<\/td><td>y<\/td><\/tr><\/tbody><\/table>/,
  );
});

test("markup in a policy body is escaped, never rendered", () => {
  const html = markdownToHtml("<script>alert(1)</script> **<img src=x>**");
  assert.doesNotMatch(html, /<script>|<img/);
  assert.match(html, /&lt;script&gt;/);
});

test("every seeded policy renders as a complete page in both languages", () => {
  for (const doc of POLICY_SEED) {
    for (const t of doc.translations) {
      const page = renderLegalPage({
        canonicalUrl: `https://example.test/legal/${doc.slug}`,
        alternateUrl: `/legal/${doc.slug}?lang=en`,
        locale: t.locale === "en" ? "en" : "ar",
        title: t.title,
        summary: t.summary,
        body: t.body,
        version: 1,
        effectiveAt: "2026-01-01T00:00:00.000Z",
      });
      assert.match(page, /^<!doctype html>/);
      assert.ok(page.includes("<h2>"), `${doc.slug}/${t.locale} has sections`);
      assert.ok(
        !page.includes("## "),
        `${doc.slug}/${t.locale} left raw markdown`,
      );
    }
  }
});

test("deletion page: in-app steps always, the email only when configured", () => {
  const base = {
    canonicalUrl: "https://example.test/delete-account",
    alternateUrl: "/delete-account?lang=en",
    privacyUrl: "/legal/privacy",
  };
  const without = renderDeletionPage({
    ...base,
    locale: "ar",
    supportEmail: null,
  });
  assert.match(without, /احذفي الحساب/);
  assert.doesNotMatch(without, /mailto:/);

  const withEmail = renderDeletionPage({
    ...base,
    locale: "en",
    supportEmail: "help@example.test",
  });
  assert.match(withEmail, /lang="en" dir="ltr"/);
  assert.match(withEmail, /mailto:help%40example\.test/);
  assert.match(withEmail, /\/legal\/privacy/);
});
