/**
 * What the files of a game say about its version: the lines, not their
 * meaning, which modules/retrodex-engine/src/versions.ts decides. The rules
 * are explained in VersionFacts.java and must give the same lines on every
 * device (modules/retrodex-engine/test/cloud/versions-expected.txt).
 */
import { closeSync, openSync, readdirSync, readFileSync, readSync, statSync } from 'node:fs';
import { join } from 'node:path';

import { child, rubyFiles, scriptCodes, scriptsFile } from './fingerprint';

const CODE = /^[A-Za-z0-9_:.@$]*version[A-Za-z0-9_]*[ \t]*=(?![=~>])[^"']*["'][^"']*[0-9]/i;
const PAPER = /^version(\.txt)?$|(read[ _-]?me|leggimi|leeme|change[ _-]?log|patch[ _-]?notes|novit).*\.(txt|md)$/i;
export const MAX_PAPER = 256 * 1024;
export const MAX_PAPERS = 6;

export const isPaper = (name: string) => PAPER.test(name);

export function codeLines(code: string, out: string[]): void {
  for (const line of code.split(/\r\n|\r|\n/)) {
    const text = line.trim();
    if (out.length < 60 && text.length <= 160 && CODE.test(text)) out.push(text);
  }
}

/** The lines with a version among the first 60 of a readme or a changelog. */
export function paperLines(name: string, text: string): string[] {
  return text
    .replace(/^\uFEFF/, '')
    .split(/\r\n|\r|\n/)
    .slice(0, 60)
    .map((l) => l.replaceAll('\t', ' ').trim())
    .filter((l) => l.length <= 160 && /[0-9]\.[0-9]/.test(l))
    .slice(0, 12)
    .map((l) => `${name}\t${l}`);
}

export function rpgFacts(game: string): { code: string[]; texts: string[] } {
  const code: string[] = [];
  const scripts = scriptsFile(game);
  for (const c of (scripts && scriptCodes(readFileSync(scripts))) || []) codeLines(c.toString('utf8'), code);
  for (const name of ['Scripts', 'Data/Scripts']) {
    const folder = child(game, name);
    if (!folder || !statSync(folder).isDirectory()) continue;
    const files: [Buffer, string][] = [];
    rubyFiles(folder, '', files, 0);
    files.sort((a, b) => Buffer.compare(a[0], b[0]));
    for (const [, path] of files) if (statSync(path).size <= 4 * 1024 * 1024) codeLines(readFileSync(path, 'utf8'), code);
  }
  const texts = readdirSync(game, { withFileTypes: true })
    .filter((f) => f.isFile() && isPaper(f.name) && statSync(join(game, f.name)).size <= MAX_PAPER)
    .map((f) => f.name)
    .sort((a, b) => Buffer.compare(Buffer.from(a), Buffer.from(b)))
    .slice(0, MAX_PAPERS)
    .flatMap((name) => paperLines(name, readFileSync(join(game, name), 'utf8')));
  return { code, texts };
}

const digit = (b: number) => b >= 0xa1 && b <= 0xaa;

/**
 * Numbers such as "4.1.1" that end a text of a GBA game of this series, after
 * "v" or "Version": "Continue v4.1.1". Its letters are not ASCII: 0xA1 is "0",
 * 0xAD the dot, 0xFF ends a text.
 */
export function romVersions(rom: string): string[] {
  const out = new Set<string>();
  const fd = openSync(rom, 'r');
  try {
    const keep = 32;
    const b = Buffer.alloc(1024 * 1024 + keep);
    let have = 0;
    for (;;) {
      const n = readSync(fd, b, have, b.length - have, null);
      if (n <= 0) break;
      have += n;
      for (let i = keep; i < have; i++) if (b[i] === 0xff && digit(b[i - 1])) endingAt(b, i, out);
      if (have < b.length) continue;
      b.copy(b, 0, have - keep, have);
      have = keep;
    }
  } finally {
    closeSync(fd);
  }
  return [...out].sort().slice(0, 20);
}

function endingAt(b: Buffer, end: number, out: Set<string>): void {
  let at = end;
  let dots = 0;
  let digits = 0;
  let text = '';
  while (at > end - 16 && (digit(b[at - 1]) || (b[at - 1] === 0xad && digits > 0))) {
    const c = b[--at];
    if (c === 0xad) {
      dots++;
      digits = 0;
      text = '.' + text;
    } else {
      digits++;
      text = String(c - 0xa1) + text;
    }
    if (digits > 2) return;
  }
  if (!digits || dots < 1 || dots > 3) return;
  // "v" or "V" with a space or a new text before it, or "Version ".
  const v = b[at - 1] === 0xea || b[at - 1] === 0xd0;
  const start = b[at - 2] === 0x00 || b[at - 2] === 0xff || b[at - 2] === 0xfe;
  const word = [0xd9, 0xe6, 0xe7, 0xdd, 0xe3, 0xe2, 0x00];
  if ((v && start) || (at >= 8 && word.every((c, i) => b[at - 7 + i] === c) && (b[at - 8] === 0xd0 || b[at - 8] === 0xea))) out.add(text);
}
