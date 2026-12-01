import assert from 'node:assert/strict';
import test from 'node:test';
import {
  AnthropicVisionAnalyzer,
  AnthropicVisionConfig,
} from './anthropic-vision-analyzer';
import { VisionAnalysisInput } from './vision-analyzer';

const SAMPLING_FIELDS = ['temperature', 'top_p', 'top_k'] as const;

interface Captured {
  url: string;
  body: Record<string, unknown>;
}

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

function config(fetchImpl: typeof fetch): AnthropicVisionConfig {
  return {
    apiKey: 'test-key',
    baseUrl: 'https://api.anthropic.test/',
    model: 'claude-sonnet-5',
    timeoutMs: 5_000,
    maxOutputTokens: 800,
    detectItems: true,
    fetch: fetchImpl,
  };
}

const INPUT: VisionAnalysisInput = {
  image: Buffer.from([0xff, 0xd8, 0xff, 0xd9]),
  mimeType: 'image/jpeg',
  measured: { colours: ['black'], pattern: 'solid', framing: 'full' },
  knownCategorySlugs: ['abayas', 'dresses'],
};

test('vision request body carries no sampling parameters', async () => {
  const reply = JSON.stringify({ brief: { colours: ['black'] }, items: [] });
  const { fetch, calls } = recordingFetch(() => jsonResponse(200, message(reply)));

  const out = await new AnthropicVisionAnalyzer(config(fetch)).analyse(INPUT);

  assert.equal(calls.length, 1);
  assert.equal(calls[0].url, 'https://api.anthropic.test/v1/messages');
  for (const field of SAMPLING_FIELDS) {
    assert.equal(field in calls[0].body, false, `request must not send ${field}`);
  }
  assert.equal(calls[0].body.model, 'claude-sonnet-5');
  assert.equal(calls[0].body.max_tokens, 800);

  const [turn] = calls[0].body.messages as Array<{ content: Array<Record<string, any>> }>;
  assert.equal(turn.content[0].type, 'image');
  assert.equal(turn.content[0].source.media_type, 'image/jpeg');
  assert.equal(turn.content[0].source.data, INPUT.image.toString('base64'));
  assert.equal(turn.content[1].type, 'text');

  assert.deepEqual(out, { brief: { colours: ['black'] }, items: [] });
});

test('vision client falls back quietly on an API error and does not retry', async () => {
  const { fetch, calls } = recordingFetch(() =>
    jsonResponse(529, { type: 'error', error: { type: 'overloaded_error', message: 'busy' } }),
  );
  const out = await new AnthropicVisionAnalyzer(config(fetch)).analyse(INPUT);
  assert.equal(out, null);
  assert.equal(calls.length, 1);
});

test('vision client falls back on a truncated or refused reply', async () => {
  for (const stop of ['max_tokens', 'refusal']) {
    const { fetch } = recordingFetch(() => jsonResponse(200, message('{"brief":', stop)));
    assert.equal(await new AnthropicVisionAnalyzer(config(fetch)).analyse(INPUT), null);
  }
});

test('vision client falls back when the transport fails', async () => {
  const failing = (async () => {
    throw new TypeError('network down');
  }) as typeof fetch;
  assert.equal(await new AnthropicVisionAnalyzer(config(failing)).analyse(INPUT), null);
});
