/**
 * The little battle of the Library (components/review-battle.tsx) at 5, 25 and
 * 100 hours of play, then the store's own window with the stars.
 *
 * The stores' rules shape it: Apple only allows its own window (guideline
 * 5.6.1), Google wants no question before its own and no button that opens it,
 * and nothing may be given in exchange. So the battle asks nothing and no tap
 * opens the stars. Whether the player voted is never known. Copies that are
 * not from a store (APK from GitHub, Windows, Mac) get a link to GitHub.
 */
import AsyncStorage from '@react-native-async-storage/async-storage';
import { requireOptionalNativeModule } from 'expo-modules-core';
import { useSyncExternalStore } from 'react';
import { AppState, Platform } from 'react-native';

import { apkUpdatesAllowed, listErrorReports } from '../../../modules/retrodex-engine';
import { openLink } from '../links';
import { isTrouble, plan, type Milestone, type Plan, type ReviewState } from './core';

export type { Milestone, Plan };

const KEY = 'retrodex.review';

export type Store = 'apple' | 'google' | 'github';

export function store(): Store {
  if (Platform.OS === 'ios') return 'apple';
  return Platform.OS === 'android' && !apkUpdatesAllowed() ? 'google' : 'github';
}

const PAGES: Record<Store, string> = {
  apple: 'https://apps.apple.com/app/id6849369371?action=write-review',
  google: 'https://play.google.com/store/apps/details?id=io.github.nelloascioneweb.retrodex&showAllReviews=true',
  github: 'https://github.com/nelloascioneweb/retrodex',
};

/** The page where a review is written, or the project's on GitHub. */
export function openReviewPage(): void {
  void openLink(PAGES[store()]).catch(() => {});
}

// Not the package's own import: this code also reaches, over the air, apps built without it.
const native = requireOptionalNativeModule<{
  isAvailableAsync(): Promise<boolean>;
  requestReview(): Promise<void>;
}>('ExpoStoreReview');

// One change at a time: two at once would lose one.
let queue: Promise<unknown> = Promise.resolve();

async function read(): Promise<ReviewState> {
  try {
    return (JSON.parse((await AsyncStorage.getItem(KEY)) ?? '{}') as ReviewState | null) ?? {};
  } catch {
    return {};
  }
}

function change(patch: Partial<ReviewState>): Promise<void> {
  const next = queue.then(async () => AsyncStorage.setItem(KEY, JSON.stringify({ ...(await read()), ...patch })));
  queue = next.catch(() => {});
  return next.catch(() => {});
}

/** Something went wrong, or the player wrote to us: not the moment, for a week. */
export function noteTrouble(time = Date.now()): void {
  void change({ trouble: time });
}

/** The same, from the reports waiting on the device: called before they are sent. */
export async function noteReports(reports: { json: string }[]): Promise<void> {
  let last = 0;
  for (const { json } of reports) {
    try {
      const report = JSON.parse(json) as Record<string, unknown>;
      if (isTrouble(report)) last = Math.max(last, Date.parse(String(report.occurred_at)) || 0);
    } catch {
      // Not readable: whoever sends them drops it.
    }
  }
  await queue;
  if (last > ((await read()).trouble ?? 0)) await change({ trouble: last });
}

let due: Plan | null = null;
const listeners = new Set<() => void>();

function setDue(next: Plan | null) {
  due = next;
  listeners.forEach((l) => l());
}

function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => void listeners.delete(listener);
}

/** What the Library has to show, as soon as nothing else is on the screen. */
export function useDue(): Plan | null {
  return useSyncExternalStore(subscribe, () => due, () => null);
}

/** Back in the Library after a game, or at the next start when the app was closed from the game. */
export async function sessionOver(totalMs: number, sessionMs: number): Promise<void> {
  if (store() !== 'github' && !native) return;
  try {
    await noteReports(listErrorReports());
    await queue;
    setDue(plan(await read(), { totalMs, sessionMs, now: Date.now() }));
  } catch {
    // Never break the Library for this.
  }
}

/** A game starts, or the player went elsewhere: what was not seen comes back another time. */
export function notNow(): void {
  if (due) setDue(null);
}

/** The battle was seen to its end; the stars still have to come. */
export function battleWon(won: Milestone, ask: boolean): Promise<void> {
  return change({ won, owed: ask && store() !== 'github' });
}

/** Google's or Apple's window. They decide if it really shows, and do not say. */
export async function askForStars(): Promise<void> {
  setDue(null);
  if (store() === 'github' || !native || AppState.currentState !== 'active') return;
  await queue;
  const { asked } = await read();
  try {
    // TestFlight, or a phone without the Play Store.
    if (!(await native.isAvailableAsync())) return;
    await change({ asked: Date.now(), owed: false });
    await native.requestReview();
  } catch {
    await change({ asked, owed: true });
  }
}

let popup = false;

/** The popups of the app (UpdatePrompt) say when one is open. */
export function setPopupOpen(open: boolean): void {
  if (popup === open) return;
  popup = open;
  listeners.forEach((l) => l());
}

export function usePopupOpen(): boolean {
  return useSyncExternalStore(subscribe, () => popup, () => false);
}
