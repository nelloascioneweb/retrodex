import AsyncStorage from '@react-native-async-storage/async-storage';
import { useSyncExternalStore } from 'react';

/** Seen the guide, whichever it was. */
const SEEN_KEY = 'retrodex.guide.seen';
/** Seen the tutorial of the 0.2.28, or said no to it. */
const TUTORIAL_KEY = 'retrodex.guide.tutorial';

/** `first`: the first start of the app. `list`: the chapters, from the Settings. `again`: who had the app already said yes. */
export type GuideMode = 'closed' | 'first' | 'list' | 'again';
type State = {
  mode: GuideMode;
  /** Not known yet (the phone is still reading if the guide was seen), open, or just closed. */
  covering: boolean;
  invited: boolean;
};

let state: State = { mode: 'closed', covering: true, invited: false };
let uncover: ReturnType<typeof setTimeout> | undefined;
const listeners = new Set<() => void>();

function set(change: Partial<State>) {
  state = { ...state, ...change };
  listeners.forEach((l) => l());
}
function subscribe(l: () => void) {
  listeners.add(l);
  return () => {
    listeners.delete(l);
  };
}

export const useGuideMode = () => useSyncExternalStore(subscribe, () => state.mode);

/**
 * The other popups wait for the guide: an iPhone shows one at a time and
 * drops the second for good.
 */
export const useGuideCovers = () => useSyncExternalStore(subscribe, () => state.covering);

/** Who had the app before this tutorial: the Library offers it, once. */
export const useGuideInvite = () => useSyncExternalStore(subscribe, () => state.invited);

function open(mode: GuideMode) {
  clearTimeout(uncover);
  set({ mode, covering: true });
}

/** Opens the guide again (Settings → Guide). */
export const openGuide = () => open('list');

export function answerInvite(yes: boolean) {
  AsyncStorage.setItem(TUTORIAL_KEY, '1').catch(() => {});
  set({ invited: false });
  if (yes) open('again');
}

export function closeGuide() {
  set({ mode: 'closed', invited: false });
  clearTimeout(uncover);
  // An iPhone shows nothing new while the guide is closing.
  uncover = setTimeout(() => set({ covering: false }), 600);
  AsyncStorage.multiSet([
    [SEEN_KEY, '1'],
    [TUTORIAL_KEY, '1'],
  ]).catch(() => {});
}

/** At the start of the app: the whole tutorial, an invitation to it, or nothing. */
export async function startGuide() {
  try {
    const [seen, tutorial] = (await AsyncStorage.multiGet([SEEN_KEY, TUTORIAL_KEY])).map(([, v]) => v);
    if (!seen) open('first');
    else set({ invited: !tutorial, covering: state.mode !== 'closed' });
  } catch {
    set({ covering: state.mode !== 'closed' });
  }
}
