import Anthropic from '@anthropic-ai/sdk';
import { Logger } from '@nestjs/common';
import { ASPECT_AR, ReviewDigest, acceptPhrasing } from './review-digest';

export interface ReviewPhraserConfig {
  /** `none` (default) or `anthropic`. */
  provider: string;
  apiKey: string;
  baseUrl: string;
  model: string;
  timeoutMs: number;
}

/**
 * Rewrites the rules-written review summary in a warmer voice — optionally.
 *
 * Off unless a key is configured, and never on a request path: the nightly
 * sweep calls it, so nobody waits on it. It is shown the digest's figures and
 * a few anonymous review excerpts (no names, no accounts), and its sentence
 * is used only if `acceptPhrasing` finds no number the digest did not carry.
 * Any failure — timeout, refusal, error, a rejected sentence — returns null
 * and the template stands.
 */
export class ReviewPhraser {
  private readonly logger = new Logger(ReviewPhraser.name);
  private readonly client: Anthropic | null;

  constructor(private readonly config: ReviewPhraserConfig) {
    this.client =
      config.provider === 'anthropic' && config.apiKey
        ? new Anthropic({
            apiKey: config.apiKey,
            baseURL: config.baseUrl,
            timeout: config.timeoutMs,
            maxRetries: 1,
          })
        : null;
  }

  get enabled(): boolean {
    return this.client !== null;
  }

  async phrase(
    productTitle: string,
    digest: ReviewDigest,
    excerpts: readonly string[],
  ): Promise<string | null> {
    if (!this.client) return null;
    const facts = {
      reviews: digest.count,
      average_rating: digest.average,
      fit_percent: digest.fit,
      praised: digest.praised.map((key) => ASPECT_AR[key]),
      criticised: digest.criticised.map((key) => ASPECT_AR[key]),
    };
    try {
      const response = await this.client.beta.messages.create({
        model: this.config.model,
        max_tokens: 1024,
        // A three-sentence summary needs little deliberation.
        output_config: { effort: 'low' },
        // On a policy decline the API re-runs the request on a fallback model
        // instead of returning nothing.
        betas: ['server-side-fallback-2026-07-01'],
        fallbacks: 'default',
        system:
          'You write the review summary shown on a product page of a women\'s fashion and beauty marketplace in Syria. ' +
          'Write two or three short sentences in Syrian colloquial Arabic, addressing the reader in the feminine. ' +
          'Use only the facts provided. Do not mention any number that is not in the facts. ' +
          'Do not name reviewers or quote them. Reply with the summary text only.',
        messages: [
          {
            role: 'user',
            content:
              `Product: ${productTitle}\n` +
              `Facts: ${JSON.stringify(facts)}\n` +
              `Review excerpts:\n${excerpts.map((text) => `- ${text}`).join('\n')}`,
          },
        ],
      });
      if (response.stop_reason === 'refusal') return null;
      const text = response.content
        .filter((block) => block.type === 'text')
        .map((block) => (block as { text: string }).text)
        .join(' ')
        .trim();
      return acceptPhrasing(text, digest) ? text : null;
    } catch (error) {
      if (error instanceof Anthropic.APIError) {
        this.logger.warn(`Review summary model returned ${error.status}; keeping the template.`);
      } else {
        this.logger.warn(`Review summary model unavailable: ${(error as Error).message}`);
      }
      return null;
    }
  }
}
