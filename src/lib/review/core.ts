/** When the little battle of the Library shows, and when the store's own stars follow it. No imports: tested in desktop/test. */

/** Hours of play, all games together: the dragon and its opponent evolve at each. */
export const MILESTONES = [5, 25, 100] as const;
export type Milestone = (typeof MILESTONES)[number];

const HOUR = 60 * 60 * 1000;
const DAY = 24 * HOUR;
/** Not after a game that was only opened and closed. */
const LONG_ENOUGH = 10 * 60 * 1000;
/** After an error, a closing or a report of the player. */
const CALM_FOR = 7 * DAY;
/** Apple shows its window at most three times a year; Google does not say how often. */
const ASK_EVERY = 120 * DAY;

export type ReviewState = {
  /** The last battle seen to its end. */
  won?: Milestone;
  /** When the store was last asked for its stars. */
  asked?: number;
  /** The battle was seen but a game started before the stars. */
  owed?: boolean;
  /** When something last went wrong. */
  trouble?: number;
};

/** What to show now: a battle (null: only the stars it still owes) and whether the stars follow. */
export type Plan = { battle: Milestone | null; ask: boolean };

/** The clock of a phone may go back: then what is "in the future" counts as recent only while it is near. */
const within = (time: number | undefined, span: number, now: number) => time !== undefined && Math.abs(now - time) < span;

export function plan(state: ReviewState, played: { totalMs: number; sessionMs: number; now: number }): Plan | null {
  const { totalMs, sessionMs, now } = played;
  if (sessionMs < LONG_ENOUGH || within(state.trouble, CALM_FOR, now)) return null;
  const reached = MILESTONES.filter((m) => totalMs >= m * HOUR).at(-1);
  const ask = !within(state.asked, ASK_EVERY, now);
  if (reached && reached > (state.won ?? 0)) return { battle: reached, ask };
  return state.owed && ask ? { battle: null, ask } : null;
}

/** Reports that say a game or the app stopped working, not e.g. a cover that was not found. */
export function isTrouble(report: Record<string, unknown>): boolean {
  if (report.kind === 'speed') return false;
  return !!report.game_path || report.kind === 'native' || report.kind === 'js_fatal';
}
