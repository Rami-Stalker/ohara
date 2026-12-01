import assert from 'node:assert/strict';
import { afterEach } from 'node:test';
import test from 'node:test';
import { emptyBrief } from '../understanding/style-brief';
import { AnthropicStylistLlm } from './anthropic-stylist-llm';

// Regression guard: current Claude models return 400 for sampling parameters,
// and this client's fallback would hide that as "the model never answers".
const SAMPLING_FIELDS = ['temperature', 'top_p', 'top_k'] as const;

const realFetch = globalThis.fetch;
afterEach(() => {
  globalThis.fetch = realFetch;
});

test('stylist request body carries no sampling parameters', async () => {
  const bodies: Array<Record<string, unknown>> = [];
  globalThis.fetch = (async (_input: RequestInfo | URL, init?: RequestInit) => {
    bodies.push(JSON.parse(String(init?.body ?? '{}')) as Record<string, unknown>);
    return new Response(
      JSON.stringify({
        stop_reason: 'end_turn',
        content: [{ type: 'text', text: '{"colours":["black"]}' }],
      }),
      { status: 200, headers: { 'content-type': 'application/json' } },
    );
  }) as typeof fetch;

  const llm = new AnthropicStylistLlm({
    apiKey: 'test-key',
    baseUrl: 'https://api.anthropic.test',
    model: 'claude-opus-5-5',
    timeoutMs: 5_000,
    maxOutputTokens: 600,
    composeReplies: true,
    effort: 'low',
  });

  const brief = await llm.extractBrief({
    message: 'أبحث عن عباية سوداء',
    history: [],
    currentBrief: emptyBrief(),
    ruleBrief: {},
  });

  assert.equal(bodies.length, 1);
  for (const field of SAMPLING_FIELDS) {
    assert.equal(field in bodies[0], false, `request must not send ${field}`);
  }
  assert.deepEqual(brief, { colours: ['black'] });
});
