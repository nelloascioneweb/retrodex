import { Platform } from 'react-native';

import { desktopBridge } from '../../../modules/retrodex-engine';
import { CLOUD_URL } from '@/cloud/config';

export type Who = 'host' | 'deez';
export type ItemName = 'dragon' | 'console' | 'win' | 'rom' | 'patch' | 'keys' | 'fix' | 'later' | 'deez';
export type ItemMode = '' | 'empty' | 'pair' | 'bug' | 'fixed';
export type AppView = { page: 'empty' | 'add' | 'lib' | 'set'; over?: 'picker' | 'sheet' | 'update'; game?: boolean; patch?: boolean };
/** What the player has to touch in the pretend app. */
export type Target = 'tab-add' | 'pick1' | 'pick2' | 'f-game' | 'f-patch' | 'import' | 'play' | 'more' | 'report' | 'restart';
export type Option = { file?: 'game' | 'patch' | 'bat'; name: string; size?: string; no?: string };

/** `text` and the other texts are keys of `guide` in the language files. */
export type Step = { chapter: number; who: Who; text: string } & (
  | { stage: 'lab'; item: ItemName; mode?: ItemMode; party?: boolean; end?: boolean }
  | { stage: 'desk' }
  | { stage: 'download' }
  | { stage: 'quiz'; options: Option[]; ok: string }
  | { stage: 'app'; view: AppView; want: Target }
  | { stage: 'devices' }
);

export const CHAPTERS = ['ch1', 'ch2', 'ch3', 'ch4', 'ch5', 'ch6'] as const;

export const onComputer = () => Platform.OS === 'web' || !!desktopBridge();

const nio = { who: 'host' } as const;
const deez = { who: 'deez' } as const;

/** The whole tutorial. An option without `no` is the right one. */
export const STEPS: Step[] = [
  { chapter: 0, ...nio, text: 'hello', stage: 'lab', item: 'dragon' },
  { chapter: 0, ...nio, text: 'what', stage: 'lab', item: 'console', mode: 'empty' },

  { chapter: 1, ...nio, text: 'win', stage: 'lab', item: 'win' },
  { chapter: 1, ...nio, text: 'rom', stage: 'lab', item: 'rom', mode: 'pair' },
  { chapter: 1, ...nio, text: 'download', stage: 'download' },
  { chapter: 1, ...deez, text: 'patch', stage: 'desk' },
  { chapter: 1, ...deez, text: 'pair', stage: 'lab', item: 'patch', mode: 'pair' },
  {
    chapter: 1, ...deez, text: 'quiz', stage: 'quiz', ok: 'quizOk',
    options: [
      { file: 'patch', name: 'patchFile', size: 'patchSize', no: 'quizPatch' },
      { file: 'game', name: 'gameFile', size: 'gameSize' },
      { file: 'bat', name: 'batFile', no: 'quizBat' },
    ],
  },

  { chapter: 2, ...nio, text: 'tapAdd', stage: 'app', view: { page: 'empty' }, want: 'tab-add' },
  { chapter: 2, ...nio, text: 'pickGame', stage: 'app', view: { page: 'add' }, want: 'pick1' },
  { chapter: 2, ...nio, text: 'fileGame', stage: 'app', view: { page: 'add', over: 'picker' }, want: 'f-game' },
  { chapter: 2, ...deez, text: 'pickPatch', stage: 'app', view: { page: 'add', game: true }, want: 'pick2' },
  { chapter: 2, ...deez, text: 'filePatch', stage: 'app', view: { page: 'add', game: true, over: 'picker' }, want: 'f-patch' },
  { chapter: 2, ...nio, text: 'import', stage: 'app', view: { page: 'add', game: true, patch: true }, want: 'import' },

  { chapter: 3, ...nio, text: 'play', stage: 'app', view: { page: 'lib' }, want: 'play' },
  ...(onComputer() ? [{ chapter: 3, ...nio, text: 'keys', stage: 'lab', item: 'keys' } as const] : []),
  { chapter: 3, ...nio, text: 'bug', stage: 'lab', item: 'fix', mode: 'bug' },
  { chapter: 3, ...nio, text: 'fixed', stage: 'lab', item: 'fix', mode: 'fixed', party: true },

  { chapter: 4, ...deez, text: 'later', stage: 'lab', item: 'later' },
  { chapter: 4, ...deez, text: 'more', stage: 'app', view: { page: 'lib' }, want: 'more' },
  { chapter: 4, ...deez, text: 'report', stage: 'app', view: { page: 'lib', over: 'sheet' }, want: 'report' },
  {
    chapter: 4, ...deez, text: 'msg', stage: 'quiz', ok: 'msgOk',
    options: [{ name: 'msgBad', no: 'msgNo' }, { name: 'msgGood' }],
  },
  { chapter: 4, ...nio, text: 'update', stage: 'app', view: { page: 'set', over: 'update' }, want: 'restart' },

  ...(CLOUD_URL ? [{ chapter: 5, ...nio, text: 'devices', stage: 'devices' } as const] : []),
  { chapter: 5, ...nio, text: 'end', stage: 'lab', item: 'deez', party: true, end: true },
];

/** Every text the white box can show: it keeps the height of the longest. */
export const SPOKEN = STEPS.flatMap((s) => [
  s.text,
  ...(s.stage === 'quiz' ? [s.ok, ...s.options.flatMap((o) => o.no ?? [])] : []),
]);
