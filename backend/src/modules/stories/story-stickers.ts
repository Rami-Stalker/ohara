import { randomBytes } from 'node:crypto';
import { BadRequestException } from '@nestjs/common';
import { StoryStickerKind } from '@prisma/client';

/**
 * Interactive story stickers — «تصويت», «اسأليني», «عدّ تنازلي» — as data.
 *
 * A sticker's definition lives in the story's payload (`payload.stickers`);
 * what viewers did with it lives in `story_sticker_responses`. Everything in
 * this file is a pure function of those two, so the shape a viewer sees, the
 * shape the author sees and the validation at creation cannot drift apart.
 *
 * The product sticker is not here: a story's products are its product tags,
 * which already drive «تسوّقي القطعة».
 */

export const MAX_STICKERS_PER_STORY = 3;
export const POLL_OPTIONS_MIN = 2;
export const POLL_OPTIONS_MAX = 4;
export const STICKER_TEXT_MAX = 80;
export const QUESTION_ANSWER_MAX = 300;
/** A countdown may run past the story's own 24 hours — a launch next week. */
export const COUNTDOWN_MAX_DAYS = 60;

export type StickerKindWire = 'poll' | 'question' | 'countdown';

interface Placement {
  /** 0–1 across the frame, from the leading edge. */
  readonly x: number;
  /** 0–1 down the frame. */
  readonly y: number;
}

export type StickerDefinition =
  | (Placement & {
      readonly id: string;
      readonly kind: 'poll';
      readonly question: string;
      readonly options: readonly string[];
    })
  | (Placement & {
      readonly id: string;
      readonly kind: 'question';
      readonly prompt: string;
    })
  | (Placement & {
      readonly id: string;
      readonly kind: 'countdown';
      readonly title: string;
      /** ISO-8601. */
      readonly endsAt: string;
    });

/** What the author sent, already shape-checked by the DTO. */
export interface StickerInput {
  kind: StickerKindWire;
  x?: number;
  y?: number;
  question?: string;
  options?: string[];
  prompt?: string;
  title?: string;
  ends_at?: string;
}

const KIND_OF: Readonly<Record<StickerKindWire, StoryStickerKind>> = {
  poll: StoryStickerKind.POLL,
  question: StoryStickerKind.QUESTION,
  countdown: StoryStickerKind.COUNTDOWN,
};

export function stickerKindOf(definition: StickerDefinition): StoryStickerKind {
  return KIND_OF[definition.kind];
}

function clean(text: string | undefined, field: string, max = STICKER_TEXT_MAX) {
  const value = (text ?? '').trim().replace(/\s+/g, ' ');
  if (!value) throw new BadRequestException(`${field} is required`);
  if (value.length > max) {
    throw new BadRequestException(`${field} is longer than ${max} characters`);
  }
  return value;
}

function unit(value: number | undefined, fallback: number): number {
  if (value === undefined || !Number.isFinite(value)) return fallback;
  return Math.min(1, Math.max(0, value));
}

/**
 * Validates what the author sent and gives each sticker a stable id.
 *
 * Throws on the first problem, worded for the developer of the client — the
 * app's own editor never lets a woman build an invalid sticker.
 */
export function buildStickers(
  inputs: readonly StickerInput[] | undefined,
  now: Date,
  newId: () => string = () => randomBytes(6).toString('hex'),
): StickerDefinition[] {
  if (!inputs?.length) return [];
  if (inputs.length > MAX_STICKERS_PER_STORY) {
    throw new BadRequestException(
      `A story carries at most ${MAX_STICKERS_PER_STORY} stickers`,
    );
  }
  return inputs.map((input, index) => {
    const placement = {
      x: unit(input.x, 0.5),
      // Stacked down the frame by default so two stickers never overlap.
      y: unit(input.y, 0.6 + index * 0.12),
    };
    switch (input.kind) {
      case 'poll': {
        const options = (input.options ?? []).map((option, i) =>
          clean(option, `options[${i}]`, 40),
        );
        if (options.length < POLL_OPTIONS_MIN || options.length > POLL_OPTIONS_MAX) {
          throw new BadRequestException(
            `A poll has ${POLL_OPTIONS_MIN} to ${POLL_OPTIONS_MAX} options`,
          );
        }
        if (new Set(options).size !== options.length) {
          throw new BadRequestException('Poll options must differ');
        }
        return {
          id: newId(),
          kind: 'poll',
          question: clean(input.question, 'question'),
          options,
          ...placement,
        };
      }
      case 'question':
        return {
          id: newId(),
          kind: 'question',
          prompt: clean(input.prompt, 'prompt'),
          ...placement,
        };
      case 'countdown': {
        const endsAt = new Date(input.ends_at ?? '');
        if (Number.isNaN(endsAt.getTime())) {
          throw new BadRequestException('ends_at must be a date');
        }
        if (endsAt.getTime() <= now.getTime()) {
          throw new BadRequestException('A countdown must end in the future');
        }
        if (endsAt.getTime() - now.getTime() > COUNTDOWN_MAX_DAYS * 86_400_000) {
          throw new BadRequestException(
            `A countdown ends within ${COUNTDOWN_MAX_DAYS} days`,
          );
        }
        return {
          id: newId(),
          kind: 'countdown',
          title: clean(input.title, 'title'),
          endsAt: endsAt.toISOString(),
          ...placement,
        };
      }
      default:
        throw new BadRequestException('Unknown sticker kind');
    }
  });
}

/** The stickers stored on a story, tolerating payloads written before them. */
export function readStickers(payload: unknown): StickerDefinition[] {
  if (!payload || typeof payload !== 'object') return [];
  const stickers = (payload as { stickers?: unknown }).stickers;
  if (!Array.isArray(stickers)) return [];
  return stickers.filter(
    (sticker): sticker is StickerDefinition =>
      !!sticker &&
      typeof sticker === 'object' &&
      typeof (sticker as { id?: unknown }).id === 'string' &&
      ['poll', 'question', 'countdown'].includes(
        (sticker as { kind?: string }).kind ?? '',
      ),
  );
}

/** One response, as the summaries need it. */
export interface ResponseRow {
  readonly stickerId: string;
  readonly userId: string;
  readonly optionIndex: number | null;
}

/**
 * A sticker as one viewer sees it.
 *
 * A poll's results are shown only once she has voted — or to the author —
 * the way every poll she has used works: seeing the tally first changes the
 * vote. Question answers are never shown to viewers.
 */
export function viewerSticker(
  definition: StickerDefinition,
  responses: readonly ResponseRow[],
  viewerId: string | undefined,
  isAuthor: boolean,
) {
  const mine = viewerId
    ? responses.find(
        (row) => row.stickerId === definition.id && row.userId === viewerId,
      )
    : undefined;
  const base = { id: definition.id, kind: definition.kind, x: definition.x, y: definition.y };

  switch (definition.kind) {
    case 'poll': {
      const votes = definition.options.map(
        (_, index) =>
          responses.filter(
            (row) => row.stickerId === definition.id && row.optionIndex === index,
          ).length,
      );
      const total = votes.reduce((sum, count) => sum + count, 0);
      const reveal = isAuthor || mine !== undefined;
      return {
        ...base,
        question: definition.question,
        options: definition.options,
        my_vote: mine?.optionIndex ?? null,
        total_votes: reveal ? total : null,
        results: reveal ? percentages(votes) : null,
      };
    }
    case 'question':
      return {
        ...base,
        prompt: definition.prompt,
        answered: mine !== undefined,
        answers_count: isAuthor
          ? responses.filter((row) => row.stickerId === definition.id).length
          : null,
      };
    case 'countdown':
      return {
        ...base,
        title: definition.title,
        ends_at: definition.endsAt,
        reminded: mine !== undefined,
        reminders_count: isAuthor
          ? responses.filter((row) => row.stickerId === definition.id).length
          : null,
      };
  }
}

/**
 * Whole percentages that add up to exactly 100 (largest remainder), so a
 * three-way poll does not read 33 / 33 / 33.
 */
export function percentages(votes: readonly number[]): number[] {
  const total = votes.reduce((sum, count) => sum + count, 0);
  if (total === 0) return votes.map(() => 0);
  const raw = votes.map((count) => (count * 100) / total);
  const floored = raw.map(Math.floor);
  let left = 100 - floored.reduce((sum, value) => sum + value, 0);
  const order = raw
    .map((value, index) => ({ index, remainder: value - Math.floor(value) }))
    .sort((a, b) => b.remainder - a.remainder);
  for (const { index } of order) {
    if (left <= 0) break;
    floored[index] += 1;
    left -= 1;
  }
  return floored;
}
