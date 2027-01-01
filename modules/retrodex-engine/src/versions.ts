/**
 * Which version of a game is installed, and of its patch: "4.1.1", "BETA 3.5".
 * The native side only copies out lines that may say it (VersionFacts.java,
 * RetrodexVersionFacts.swift, desktop/src/version-facts.ts); what they mean is
 * decided here, the same on every device. Unsure means nothing: a wrong number
 * is worse than none.
 */

/** Raise it when the rules change: every game is looked at again, once. */
export const VERSION_RULES = 1;

export type VersionFacts = {
  /** "rgss", "gba", "nds"… */
  system: string;
  /** Lines of the game's scripts that give a value to something called "version". */
  code: string[];
  /** Lines with a number from the readme and changelog files beside the game: "file\tline". */
  texts: string[];
  /** The same, from the archive of the patch. */
  patchTexts: string[];
  /** Whole texts inside a GBA ROM that end with a version: "4.1.1". */
  rom: string[];
  iniTitle?: string | null;
  /** Names of the files and of the folder it came from. */
  source?: string | null;
  folder?: string | null;
  patchName?: string | null;
  patchSource?: string | null;
  patchLanguage?: string | null;
};

export type GameVersions = { game?: string; patch?: string };

/** A number with at least one dot; not a date, a piece of a longer number, or "x86_64". */
const NUMBER = /(^|[^\dx.])(\d{1,3}(?:\.\d{1,3}){1,3}(?:[a-z](?![a-z0-9]))?)(?!\d|\.\d)/i;
const STAGE = /\b(beta|alpha)\b/i;
const LANGUAGE = /(^|[^a-z])(ita|italian[oa]?|eng?|english|esp?|espa[nñ]ol|spanish|fra?|fran[cç]ais|french|deu|ger|german|por|traduzione|translation|patch)(?![a-z])/i;

/** A patch that puts the game in another language, not the hack itself (those are in English). */
const TRANSLATED = /(^|[^a-z])(ita|italian[oa]?|esp?|espa[nñ]ol|spanish|fra?|fran[cç]ais|french|deu|ger|german|por|traduzione|translation)(?![a-z])/i;

/** The version in a text, with "beta" or "alpha" when that is said just before it. */
function inText(text: string): string | null {
  const hit = NUMBER.exec(text);
  if (!hit) return null;
  const before = /\b(beta|alpha)[\s_-]*v?\.?\s*$/i.exec(text.slice(0, hit.index + hit[1].length));
  return (before ? `${before[1].toUpperCase()} ` : '') + hit[2];
}

/** The version in the name of a file. */
function inName(name: string | null | undefined): string | null {
  if (!name) return null;
  const clean = name
    .replace(/^.*[\\/]/, '')
    .replace(/\.(zip|rar|7z|gba|gbc?|nds|ips|ups|bps|xdelta)$/i, '')
    // "Emerald (USA 1.0)" says which cartridge the patch is for.
    .replace(/[([][^)\]]*\b(usa|europe|japan)\b[^)\]]*[)\]]/gi, ' ')
    // "ReminiscenciaV2_3"
    .replace(/(\d)_(?=\d)/g, '$1.')
    .replace(/_/g, ' ')
    // "Part.1.REDUX.-.1.0.0": dots in place of spaces.
    .replace(/(\D)\.+/g, '$1 ')
    .replace(/\.+(?=\D)/g, ' ');
  // "Quetzal Alpha 9v1", "beta30d": without a dot, only after these words.
  const stage = /\b(beta|alpha)[\s-]*(\d{1,3}(?:v\d{1,2}|[a-z])?)(?![\w.])/i.exec(clean);
  return inText(clean) ?? (stage ? `${stage[1].toUpperCase()} ${stage[2]}` : null);
}

const parts = (version: string) => (/\d+(?:\.\d+)*/.exec(version)?.[0] ?? '').split('.').map(Number);

/** Below 0 when [a] is older than [b]. */
export function compareVersions(a: string, b: string): number {
  const [x, y] = [parts(a), parts(b)];
  for (let i = 0; i < Math.max(x.length, y.length); i++) {
    const d = (x[i] ?? 0) - (y[i] ?? 0);
    if (d) return d;
  }
  return Number(!STAGE.test(a)) - Number(!STAGE.test(b));
}

const newest = (versions: string[]): string | null => versions.reduce<string | null>((a, b) => (a && compareVersions(a, b) >= 0 ? a : b), null);

/** Versions of what the game is made with, not of the game. */
const NOT_THE_GAME = /essentials|mkxp|gen_?\d|plugin|joiplay|kirin|assets|major|minor|dep_|ruby|rgss|save|encounter|map|hoenn|format|file/i;
const THE_GAME = /game|juego|jeu|gioco|jogo|spiel/i;

/** The version the scripts give: the author often keeps two, one never touched again. */
function inCode(code: string[]): string | null {
  const own: string[] = [];
  const other: string[] = [];
  for (const line of code) {
    const [, name, value] = /^([^=]*?)\s*=\s*(.*)$/.exec(line) ?? [];
    if (!name || NOT_THE_GAME.test(name)) continue;
    const quoted = /["']([^"']*)["']/.exec(value)?.[1];
    const version = quoted && quoted.length <= 24 ? inText(quoted) : null;
    // 1.0.0 is what Pokémon Essentials writes until the author changes it.
    if (!version || version === '1.0.0') continue;
    if (THE_GAME.test(name)) own.push(version);
    else if (/[a-z0-9]_?version$/i.test(name) && !/^[@:.]|^version$/i.test(name)) other.push(version);
  }
  return newest(own) ?? (new Set(other).size === 1 ? other[0] : null);
}

/** The title in Game.ini, unless its number is the one of Essentials. */
function inTitle(facts: VersionFacts): string | null {
  const version = inText(facts.iniTitle ?? '');
  if (!version) return null;
  const tools = facts.code.filter((l) => /^(\w*essentials\w*version|version)\s*=/i.test(l)).map(inText);
  return tools.includes(version) ? null : version;
}

/** "version.txt" holds the number alone. */
function inVersionFile(texts: string[]): string | null {
  const found = texts.filter((t) => /^version(\.txt)?\t/i.test(t)).map((t) => t.split('\t')[1]);
  return found.length === 1 && /^v?[\d.]+[a-z]?$/i.test(found[0]) ? inText(found[0]) : null;
}

/** The first number of a changelog, when it opens a paragraph: the newest is on top. */
function inChangelog(texts: string[]): string | null {
  for (const text of texts) {
    const [file, line] = text.split('\t');
    if (!/change|notes|novit/i.test(file)) continue;
    const hit = /^[\W_]*(?:version[ei]?|versi[oó]n|ver\.?)?\s*v?(\d{1,3}(?:\.\d{1,3}){1,3}[a-z]?)(?=$|[\s:([-])/i.exec(line);
    if (hit) return hit[1];
  }
  return null;
}

/** "patch v1.6", "Versione patch ....... v1.0". */
function saidOfPatch(texts: string[]): string | null {
  for (const text of texts) {
    const hit = /\bpatch\b[\s.:_-]*(?:version[ei]?|ver\.?)?[\s.:_-]*v?\.?\s?(\d{1,3}(?:\.\d{1,3}){1,3}[a-z]?)(?![\d]|\.\d)/i.exec(text.split('\t')[1] ?? '');
    if (hit) return hit[1];
  }
  return null;
}

/** Papers in the language of the translation come from the patch, also when the game was added already patched. */
const ofTranslation = (texts: string[]) => texts.filter((t) => /^[^\t]*(leggimi|leeme)/i.test(t));

const sameMajor = (a: string, b: string) => parts(a)[0] === parts(b)[0];

function romVersions(facts: VersionFacts): GameVersions {
  // The patch makes the hack: its number is the game's.
  const name = facts.patchName ? inName(facts.patchName) ?? inName(facts.patchSource) ?? inChangelog(facts.patchTexts) : inName(facts.source);
  const inside = [...new Set(facts.rom)];
  // Several numbers in a ROM are of anything: only one the name confirms counts.
  const rom = inside.length === 1 ? inside[0] : inside.find((v) => name && compareVersions(v, name) === 0) ?? null;
  // "Some Hack ITA 0.9.bps" on a game that says 1.3.1: the number of the translation.
  if (rom && name && TRANSLATED.test(`${facts.patchName ?? ''} ${facts.patchSource ?? ''}`) && (!sameMajor(rom, name) || compareVersions(name, rom) < 0)) return { game: rom, patch: name };
  if (rom && name && sameMajor(rom, name)) return { game: compareVersions(name, rom) > 0 ? name : rom };
  return { game: name ?? rom ?? undefined };
}

export function gameVersions(facts: VersionFacts): GameVersions {
  if (facts.system !== 'rgss') return romVersions(facts);
  const code = inCode(facts.code);
  const file = inName(facts.source) ?? inName(facts.folder);
  // "Name ITA v2.zip": the number of a translation, when the game says another.
  const translated = LANGUAGE.test(facts.source ?? '');
  let game: string | null;
  let fromName: string | null = null;
  if (code && file) {
    if (sameMajor(code, file)) game = compareVersions(file, code) > 0 ? file : code;
    else {
      // Alone, the author's own name is truer than a constant nobody updates.
      game = translated ? code : file;
      if (translated) fromName = file;
    }
  } else game = code ?? file ?? inTitle(facts) ?? inVersionFile(facts.texts) ?? (facts.patchName ? null : inChangelog(facts.texts));

  if (game && !facts.patchName) {
    // Fire Ash: 3.7.0 in the scripts, "Version 3.7.1" on top of its changelog.
    const log = inChangelog(facts.texts);
    if (log && compareVersions(log, game) > 0 && parts(log).slice(0, 2).join() === parts(game).slice(0, 2).join()) game = log;
  }

  let patch: string | null = null;
  if (facts.patchName || facts.patchLanguage) {
    patch =
      saidOfPatch(facts.patchTexts) ?? inName(facts.patchName) ?? inName(facts.patchSource) ?? inChangelog(facts.patchTexts) ??
      // A patch put on before 0.2.28: its papers are beside the game.
      saidOfPatch(facts.texts) ?? fromName;
  } else patch = saidOfPatch(ofTranslation(facts.texts)) ?? fromName;
  return { game: game ?? undefined, patch: patch ?? undefined };
}
