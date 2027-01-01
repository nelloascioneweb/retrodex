/**
 * Guesses the language of a game from its folder path and title, e.g.
 * "ReUnion_ITA" or "Re:Union (Patch Italiana)". Returns a short badge label
 * such as "ITA", or null when nothing hints at a language.
 *
 * Temporary source: once the import flow takes the patch as a separate file,
 * the language comes from the patch itself.
 */
const LANGUAGES: { label: string; words: string[]; codes: string[] }[] = [
  { label: 'ITA', words: ['ita', 'italiano', 'italiana', 'italian'], codes: ['IT'] },
  { label: 'ENG', words: ['eng', 'english', 'inglese'], codes: ['EN'] },
  { label: 'ESP', words: ['esp', 'spa', 'espanol', 'español', 'spanish'], codes: ['ES'] },
  { label: 'FRA', words: ['fra', 'fre', 'francais', 'français', 'french'], codes: ['FR'] },
  { label: 'DEU', words: ['deu', 'ger', 'deutsch', 'german'], codes: ['DE'] },
  { label: 'POR', words: ['por', 'portugues', 'português', 'portuguese', 'ptbr'], codes: ['PT', 'BR'] },
];

export function guessLanguage(path: string, title: string): string | null {
  // Last two folders only: the rest is the app's own storage path.
  const text = [...path.split('/').slice(-2), title].join(' ');
  const tokens = text.split(/[^\p{L}\p{N}]+/u).filter(Boolean);
  for (const lang of LANGUAGES) {
    const found = tokens.some(
      // Two-letter codes only in capitals, so "It" in a title doesn't count.
      (tok) => lang.words.includes(tok.toLowerCase()) || lang.codes.includes(tok)
    );
    if (found) return lang.label;
  }
  return null;
}
