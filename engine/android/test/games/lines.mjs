/** The lines of round.txt, without the words of the game (the log is public),
 * and their comparison with expected/<game>.txt. */

// Speed and other things that change at every run.
const CHANGING = /frames per second|late frames|picture still|: speed \d|^speed \d|screen size|previous game|a letter grid|save made by another|^hidden:|^StringInput#getc first/;
/** A correction that did not find what it corrects. */
export const LOST = /script differs|script .* not found|not set\b|not fixed|skipped|left as (?:it is|they are)|drawn as before|not applied|not made|not ready|not read\b|not changed|not added|syntax error still/;

/** "044:TextEntry in update": no line numbers, they move at every correction. */
export function place(p) {
  const m = /^(.*?):\d+(?::in [`'](.*)')?$/.exec(p.trim());
  if (!m) return '?';
  return `${m[1].split('/').pop()}${m[2] ? ` in ${m[2]}` : ''}`;
}
const unknown = (message) => /(undefined (?:local variable or )?method [`'][^'\s]+'|uninitialized constant [\w:]+|undefined local variable or method [`'][^'\s]+'|wrong number of arguments[^|]*?\)|stack level too deep)/.exec(message)?.[1] ?? '';

export function clean(line) {
  const [kind, ...rest] = line.split('\t');
  const text = rest.join('\t');
  if (kind === 'fix') {
    const t = text.replace(/^\[Retrodex\] /, '');
    // An error met and handled ("Errno::ENOENT: ..."): not a correction.
    if (CHANGING.test(t) || /^(?:[A-Z]\w*(?:::\w+)+|[A-Z]\w*Error): /.test(t)) return null;
    // Names of the game's files, and many.
    if (/^(?:missing file|path case|preload active)\b/.test(t)) return null;
    const ours = /script differs/.test(t);
    return ['fix', t
      .replace(/(event script fixed for Ruby 1\.8): .*/, '$1')
      .replace(/(change to \S+ not made): ([\w:]+): .*/, '$1: $2')
      .replace(/([A-Z]\w*(?:::\w+)*(?:Error|::E[A-Z]+)): .*/, '$1')
      .replace(/archive .*: (\d+) names/, 'archive: $1 names')
      .replace(ours ? /$^/ : /"[^"]*"/g, '"..."')
      // A file whose name had lost its accents.
      .replace(/name repaired: .*/, 'name repaired')
      .replace(/ @ .*/, '')];
  }
  if (kind === 'error') {
    const [where, type, message = '', places = ''] = rest;
    return ['error', `${where}: ${type} ${unknown(message)} @ ${places.split(' < ').slice(0, 3).map(place).join(' < ')}`.replace(/\s+/g, ' ')];
  }
  return ['step', 'text', 'info'].includes(kind) ? [kind, text] : null;
}

/** All the lines of a round, each once: "fix: ...", "step: ...". */
export function gather(raw) {
  const out = new Set();
  for (const line of raw.split('\n')) {
    const c = line && clean(line);
    if (c) out.add(`${c[0]}: ${c[1]}`);
  }
  return [...out];
}

const TIME = 'not finished in its time';
const LATE = new RegExp(`^step: play \\w+: ${TIME}$`);

/** expected/<game>.txt: "= line" must be there, "~ line" may be there, "#" is a note.
 * red: what fails the game. news: what the list does not know yet. */
export function compare(lines, expected) {
  const must = new Set();
  const may = new Set();
  for (const l of expected.split('\n')) {
    if (l.startsWith('= ')) must.add(l.slice(2).trim());
    else if (l.startsWith('~ ')) may.add(l.slice(2).trim());
  }
  const got = new Set(lines);
  // The machines are not all as fast, and a battle is not as long every time:
  // some that end late are only told, more than a third of what is played are
  // no longer a slow machine.
  const played = [...must].filter((l) => LATE.test(l.replace(/: done$/, `: ${TIME}`))).length;
  const late = [...must].filter((l) => LATE.test(l.replace(/: done$/, `: ${TIME}`)) && !got.has(l) && got.has(l.replace(/: done$/, `: ${TIME}`)));
  const missing = [...must].filter((l) => !got.has(l) && !(late.length * 3 <= played && late.includes(l)));
  const extra = lines.filter((l) => !must.has(l) && !may.has(l) && !l.startsWith('info: '));
  const bad = (l) => l.startsWith('error: ') || (l.startsWith('fix: ') && LOST.test(l)) || (l.startsWith('step: ') && !/^step: play \w+: done$/.test(l) && !LATE.test(l));
  return { known: must.size > 0, missing, red: extra.filter(bad), news: extra.filter((l) => !bad(l)) };
}

/** A first list from a round: what is in it becomes what is expected, but not
 * its errors nor what the tool left halfway. */
const halfway = (l) => l.startsWith('error: ') || /: (?:not finished in its time|ERROR)$/.test(l);
export const propose = (lines) =>
  lines.filter((l) => !l.startsWith('info: ')).map((l) => `${halfway(l) ? '~' : '='} ${l}`).join('\n');
