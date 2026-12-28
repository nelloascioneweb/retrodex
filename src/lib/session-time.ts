/** Longest session counted, so a game left open overnight doesn't add 10 hours. */
const MAX_SESSION_MS = 8 * 60 * 60 * 1000;

export type GameStats = {
  /** When the game was last started (milliseconds). */
  last: number;
  /** Total time spent in the game (milliseconds). */
  totalMs: number;
  /** When the game was added (milliseconds): it starts on top of the Library. */
  added?: number;
  /** When the session not yet counted started: the phone may turn off in the middle of it. */
  open?: number;
};

/** With the session from [start] to [end] in the total, and no longer open. */
export function counted({ last, totalMs, added }: GameStats, start: number, end: number): GameStats {
  const ms = Math.min(Math.max(0, end - start), MAX_SESSION_MS);
  return { last, totalMs: totalMs + ms, ...(added !== undefined && { added }) };
}
