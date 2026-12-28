/**
 * The cheats of a GBA, GB or DS game: codes that the player adds (Retrodex has
 * none), kept in "cheats.txt" in the game's folder. The app writes the list, the
 * players only turn its lines on and off (Cheats.java, RetrodexCheats.h):
 *
 *   retrodex-cheats 1 ok      "ok" once the player has read the warning
 *   + Money                   on
 *   82025840 270F
 *   - Walk through walls      off
 *   509197D3 542975F4
 *   78DA95DF 44018CB4
 */
export type Cheat = { name: string; code: string; on: boolean };
export type CheatList = { accepted: boolean; cheats: Cheat[] };
export type CodeKind = 'ar' | 'arGs' | 'cb' | 'gs' | 'gg';
export type CodeCheck =
  | { ok: true; code: string; lines: number; kinds: CodeKind[] }
  | { ok: false; reason: 'empty' | 'line' | 'long'; line: number };

const HEAD = 'retrodex-cheats 1';
/** More than any known code; the emulator reads one in a single go. */
export const MAX_LINES = 500;
export const MAX_NAME = 60;

const oneLine = (name: string) => name.replace(/\s+/g, ' ').trim().slice(0, MAX_NAME).trim();

export function parseCheats(text: string): CheatList {
  const [head, ...lines] = text.split(/\r?\n/);
  const list: CheatList = { accepted: false, cheats: [] };
  if (!head.startsWith(HEAD)) return list;
  list.accepted = head.slice(HEAD.length).trim() === 'ok';
  for (const line of lines) {
    if (/^[+-] /.test(line)) list.cheats.push({ name: line.slice(2), code: '', on: line[0] === '+' });
    else if (line && list.cheats.length) {
      const last = list.cheats[list.cheats.length - 1];
      last.code += (last.code && '\n') + line;
    }
  }
  return list;
}

/** A CodeBreaker "9" line encrypts the codes after it, those of the other cheats too: it goes first. */
const isKey = (c: Cheat) => /^9[0-9A-F]{7} [0-9A-F]{4}$/m.test(c.code);

export function writeCheats({ accepted, cheats }: CheatList): string {
  const sorted = [...cheats.filter(isKey), ...cheats.filter((c) => !isKey(c))];
  const body = sorted.map((c) => `${c.on ? '+' : '-'} ${oneLine(c.name)}\n${c.code}\n`);
  return `${HEAD}${accepted ? ' ok' : ''}\n${body.join('')}`;
}

const all = (line: string, one: RegExp) => line.match(one) ?? [];
const pair = (digits: string) => `${digits.slice(0, 8)} ${digits.slice(8)}`;

/** One pasted line as the lines the emulators read, or null when it is not a code for this console. */
function readLine(line: string, system: string): { kind: CodeKind; codes: string[] } | null {
  if (system === 'gba' || system === 'nds') {
    if (system === 'gba' && /^([0-9A-F]{8} ?[0-9A-F]{4}(?![0-9A-F]) ?)+$/.test(line))
      return { kind: 'cb', codes: all(line, /[0-9A-F]{8} ?[0-9A-F]{4}/g).map((c) => pair(c.replace(' ', ''))) };
    if (/^([0-9A-F]{8} ?[0-9A-F]{8} ?)+$/.test(line))
      return { kind: system === 'nds' ? 'ar' : 'arGs', codes: all(line, /[0-9A-F]{8} ?[0-9A-F]{8}/g).map((c) => pair(c.replace(' ', ''))) };
    return null;
  }
  const codes = line.split(' ');
  if (codes.every((c) => /^[0-9A-F]{8}$/.test(c))) return { kind: 'gs', codes };
  if (codes.every((c) => /^[0-9A-F]{3}-[0-9A-F]{3}(-[0-9A-F]{3})?$/.test(c))) return { kind: 'gg', codes };
  if (codes.every((c) => /^[0-9A-F]{6}-[0-9A-F]{2}$/.test(c))) return { kind: 'cb', codes };
  return null;
}

/** Whether a pasted text is made of codes for this console, and the text as the emulators want it. */
export function checkCode(text: string, system: string): CodeCheck {
  const codes: string[] = [];
  const kinds: CodeKind[] = [];
  const lines = text.toUpperCase().split(/\r?\n/);
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].replace(/[\s+\u00a0\u200b\ufeff]+/g, ' ').trim();
    if (!line) continue;
    const read = readLine(line, system);
    if (!read) return { ok: false, reason: 'line', line: i + 1 };
    codes.push(...read.codes);
    if (!kinds.includes(read.kind)) kinds.push(read.kind);
  }
  if (!codes.length) return { ok: false, reason: 'empty', line: 0 };
  if (codes.length > MAX_LINES) return { ok: false, reason: 'long', line: 0 };
  return { ok: true, code: codes.join('\n'), lines: codes.length, kinds };
}
