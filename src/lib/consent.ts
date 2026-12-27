/**
 * On iPhone and iPad the anonymous data (error reports, how smooth the games
 * are, the players counter) starts only after a yes: the App Store wants it
 * asked, also when it says nothing about who the player is (guideline 5.1.1).
 * Elsewhere it is on until turned off in Settings, as the guide explains.
 *
 * Until the answer nothing is sent, and the error reports wait. The answer
 * sets the three switches of Settings, which can be changed one by one later.
 */
import AsyncStorage from '@react-native-async-storage/async-storage';
import { useSyncExternalStore } from 'react';

import { flushErrorReports, ON_BY_DEFAULT, setReportingEnabled } from './error-report';
import { askAfterGame } from './notifications';
import { setOnlineEnabled } from './online-players';
import { checkFixedProblems } from './resolved-reports';
import { setSpeedReportEnabled } from './speed-report';

const KEY = 'retrodex.anonymousData.asked';

export type Consent = 'unknown' | 'ask' | 'done';
let state: Consent = ON_BY_DEFAULT ? 'done' : 'unknown';
const listeners = new Set<() => void>();

function set(next: Consent) {
  state = next;
  listeners.forEach((l) => l());
}

if (state === 'unknown') {
  AsyncStorage.getItem(KEY)
    .then((asked) => set(asked ? 'done' : 'ask'))
    .catch(() => set('ask'));
}

/** Whether the question is still to be answered ('unknown' while it is read). */
export function useConsent(): Consent {
  return useSyncExternalStore(
    (l) => {
      listeners.add(l);
      return () => listeners.delete(l);
    },
    () => state,
  );
}

export async function answerConsent(yes: boolean): Promise<void> {
  // The switches first: closed half way, the question comes back.
  try {
    await setReportingEnabled(yes);
    await setSpeedReportEnabled(yes);
    await setOnlineEnabled(yes);
    await AsyncStorage.setItem(KEY, '1');
  } catch {
    // Not saved: asked again at the next start.
  }
  set('done');
  void flushErrorReports();
  // The checks at the start found the reports off: without this, news on a
  // report sent before the question, and the offer of a notification about it,
  // would wait for the next opening.
  if (!yes) return;
  void checkFixedProblems(true);
  void askAfterGame(false);
}
