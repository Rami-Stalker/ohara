import assert from 'node:assert/strict';
import test from 'node:test';
import { TrendInsightKind, TrendInsightSeverity } from '@prisma/client';
import { AnthropicTrendLlm, AnthropicTrendConfig } from './anthropic-trend-llm';
import { PhrasingRequest } from './trend-llm';

const SAMPLING_FIELDS = ['temperature', 'top_p', 'top_k'] as const;

interface Captured {
  url: string;
  body: Record<string, unknown>;
}

/** A fetch stand-in that records every request and answers with `reply`. */
function recordingFetch(reply: () => Response): {
  fetch: typeof fetch;
  calls: Captured[];
} {
  const calls: Captured[] = [];
  const fake = (async (input: RequestInfo | URL, init?: RequestInit) => {
    calls.push({
      url: String(input),
      body: JSON.parse(String(init?.body ?? '{}')) as Record<string, unknown>,
    });
    return reply();
  }) as typeof fetch;
  return { fetch: fake, calls };
}

function jsonResponse(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json' },
  });
}

function message(text: string, stopReason = 'end_turn') {
  return {
    id: 'msg_test',
    type: 'message',
    role: 'assistant',
    model: 'claude-sonnet-5',
    content: [{ type: 'text', text }],
    stop_reason: stopReason,
    stop_sequence: null,
    usage: { input_tokens: 1, output_tokens: 1 },
  };
}

function config(fetchImpl: typeof fetch): AnthropicTrendConfig {
  return {
    apiKey: 'test-key',
    baseUrl: 'https://api.anthropic.test',
    model: 'claude-sonnet-5',
    timeoutMs: 5_000,
    maxOutputTokens: 2_000,
    batchSize: 10,
    fetch: fetchImpl,
  };
}

const FINDING: PhrasingRequest = {
  dedupeKey: 'rising:abaya-black',
  kind: TrendInsightKind.RISING_DEMAND,
  severity: TrendInsightSeverity.OPPORTUNITY,
  subjectLabel: 'عباية سوداء',
  metrics: { growthPct: 34 },
  fallback: { titleAr: 'طلب متزايد', bodyAr: 'ارتفع الطلب ٣٤٪.', actionAr: null },
  audience: 'SELLER',
};

test('trend request body carries no sampling parameters', async () => {
  const reply = JSON.stringify([
    {
      id: FINDING.dedupeKey,
      title_ar: 'طلب متزايد على العباية السوداء',
      body_ar: 'ارتفع الطلب على عباءتك السوداء بنسبة 34٪ هذا الأسبوع.',
      action_ar: null,
    },
  ]);
  const { fetch, calls } = recordingFetch(() => jsonResponse(200, message(reply)));
  const llm = new AnthropicTrendLlm(config(fetch));

  const out = await llm.phrase([FINDING]);

  assert.equal(calls.length, 1);
  assert.equal(calls[0].url, 'https://api.anthropic.test/v1/messages');
  for (const field of SAMPLING_FIELDS) {
    assert.equal(field in calls[0].body, false, `request must not send ${field}`);
  }
  assert.equal(calls[0].body.model, 'claude-sonnet-5');
  assert.equal(typeof calls[0].body.max_tokens, 'number');
  assert.equal(typeof calls[0].body.system, 'string');
  assert.equal(out.get(FINDING.dedupeKey)?.titleAr, 'طلب متزايد على العباية السوداء');
});

test('trend client falls back quietly on an API error and does not retry', async () => {
  const { fetch, calls } = recordingFetch(() =>
    jsonResponse(400, {
      type: 'error',
      error: { type: 'invalid_request_error', message: 'bad request' },
    }),
  );
  const llm = new AnthropicTrendLlm(config(fetch));

  const out = await llm.phrase([FINDING]);

  assert.equal(out.size, 0);
  assert.equal(calls.length, 1);
});

test('trend client falls back on a refusal', async () => {
  const { fetch } = recordingFetch(() => jsonResponse(200, message('', 'refusal')));
  const out = await new AnthropicTrendLlm(config(fetch)).phrase([FINDING]);
  assert.equal(out.size, 0);
});

test('trend client sends nothing when no key is configured', async () => {
  const { fetch, calls } = recordingFetch(() => jsonResponse(200, message('[]')));
  const out = await new AnthropicTrendLlm({ ...config(fetch), apiKey: '' }).phrase([FINDING]);
  assert.equal(out.size, 0);
  assert.equal(calls.length, 0);
});
