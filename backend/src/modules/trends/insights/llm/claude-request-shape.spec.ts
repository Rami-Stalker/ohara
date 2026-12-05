import assert from "node:assert/strict";
import test from "node:test";

import { AnthropicVisionAnalyzer } from "../../../visual-search/understanding/vision/anthropic-vision-analyzer";
import { AnthropicTrendLlm } from "./anthropic-trend-llm";

/**
 * Current Claude models answer 400 to `temperature`, `top_p` and `top_k`, so
 * a request carrying one silently falls back to the templates every time.
 */
const SAMPLING = ["temperature", "top_p", "top_k"];

async function captureBody(
  run: () => Promise<unknown>,
): Promise<Record<string, unknown>> {
  const original = globalThis.fetch;
  let body: Record<string, unknown> | undefined;
  globalThis.fetch = (async (_url: unknown, init?: { body?: string }) => {
    body = JSON.parse(init?.body ?? "{}");
    return new Response("{}", { status: 500 });
  }) as typeof fetch;
  try {
    await run().catch(() => undefined);
  } finally {
    globalThis.fetch = original;
  }
  assert.ok(body, "the client sent a request");
  return body;
}

const base = {
  apiKey: "k",
  baseUrl: "https://api.anthropic.com",
  model: "claude-sonnet-5",
  timeoutMs: 1000,
  maxOutputTokens: 100,
};

test("the trend phraser sends no sampling parameters", async () => {
  const llm = new AnthropicTrendLlm({ ...base, batchSize: 5 } as never);
  const body = await captureBody(() =>
    llm.phrase([
      { key: "a", facts: {}, template: { title: "t", body: "b" } } as never,
    ]),
  );
  for (const name of SAMPLING) assert.equal(name in body, false, name);
});

test("the vision analyser sends no sampling parameters", async () => {
  const vision = new AnthropicVisionAnalyzer(base as never);
  const body = await captureBody(() =>
    vision.analyse({
      image: Buffer.from("x"),
      mimeType: "image/jpeg",
      measured: { colours: [], pattern: "solid", framing: "flat" },
      knownCategorySlugs: [],
    }),
  );
  for (const name of SAMPLING) assert.equal(name in body, false, name);
});
