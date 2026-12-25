// The Windows and Mac app: no notifications, the notice inside the app says it all.
import { useSyncExternalStore } from 'react';

import type { NotifyAsk, NotifyChoices, NotifyKind } from './notifications';

export type { NotifyAsk, NotifyChoices, NotifyKind };

const none: NotifyChoices = { reports: null, versions: null };
let ask: NotifyAsk | null = null;
const listeners = new Set<() => void>();

function setAsk(next: NotifyAsk | null) {
  ask = next;
  listeners.forEach((l) => l());
}

export const useNotifyChoices = () => none;
export const notifyChoices = async () => none;
export const canNotify = (_kind: NotifyKind) => false;
export const notifyAllowed = async () => false;
export const chooseNotify = async (_kind: NotifyKind, _on: boolean, _fromSettings?: boolean) => false;
export const clearNotifications = () => {};
export const askAfterGame = async (_playedAWhile: boolean) => {};
export const answerAsk = async (_yes: boolean) => {};
export const startNotifications = (_onOpen: (kind: NotifyKind) => void) => () => {};

export const useNotifyAsk = () =>
  useSyncExternalStore(
    (l) => {
      listeners.add(l);
      return () => listeners.delete(l);
    },
    () => ask,
  );

export async function reportSent(onDone?: () => void): Promise<void> {
  setAsk({ kind: 'reports', step: 'told', quiet: false, onDone });
}

export function closeAsk(): void {
  const done = ask?.onDone;
  setAsk(null);
  if (done) setTimeout(done, 400);
}

// The type check fails here when the phone has a function that is missing above.
type Missing = Exclude<keyof typeof import('./notifications'), keyof typeof import('./notifications.web') | 'syncNotify'>;
true satisfies [Missing] extends [never] ? true : Missing;
