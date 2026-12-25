/**
 * Notifications on the phone, delivered by Expo through Google and Apple:
 *
 * - "reports": a problem this player had was fixed (or has news), whether they
 *   wrote about it or the app sent it by itself: the same as the notice in the app;
 * - "versions": a new version is out. Android only: on iPhone TestFlight
 *   already says it, and a computer updates by itself.
 *
 * Nothing is asked to Google or Apple before the player says yes to our own
 * question, and each of the two has its own yes. The server
 * (supabase/sql/notifications.sql) then keeps the code that reaches this
 * phone, next to the random installation id of the error reports, and
 * forgets it when both are off. The texts are written there, and nothing
 * else can send them.
 *
 * The notice inside the app (resolved-reports.ts) does not depend on any of this.
 */
import AsyncStorage from '@react-native-async-storage/async-storage';
import Constants from 'expo-constants';
import * as Notifications from 'expo-notifications';
import { AndroidImportance } from 'expo-notifications';
import { useSyncExternalStore } from 'react';
import { AppState, Linking, Platform } from 'react-native';

import {
  addNotificationListener,
  apkUpdatesAllowed,
  notificationsAvailable,
  takeOpenedNotification,
} from '../../modules/retrodex-engine';
import i18n from '@/i18n';
import { installId, isReportingEnabled, SUPABASE_KEY, SUPABASE_URL } from '@/lib/error-report';

export type NotifyKind = 'reports' | 'versions';
/** null: never asked. */
export type NotifyChoices = Record<NotifyKind, boolean | null>;

const CHOICES_KEY = 'retrodex.notify.choices';
/** What the server knows of this phone, and since when. */
const SENT_KEY = 'retrodex.notify.sent';
/** The name is of 0.2.20: who already closed that question is not asked again. */
const ASKED_WAITING_KEY = 'retrodex.notify.askedOld';
const SEND_AGAIN_AFTER = 24 * 60 * 60 * 1000;
/** Only for the trial on an emulator, which cannot reach Google (cloud/phone-test/notify.mjs). */
const TEST_TOKEN = process.env.EXPO_PUBLIC_PUSH_TOKEN;

let choices: NotifyChoices = { reports: null, versions: null };
const listeners = new Set<() => void>();
const loaded = AsyncStorage.getItem(CHOICES_KEY)
  .then((saved) => saved && set({ ...choices, ...(JSON.parse(saved) as Partial<NotifyChoices>) }))
  .catch(() => {});

function set(next: NotifyChoices) {
  choices = next;
  listeners.forEach((l) => l());
}

function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

export function useNotifyChoices(): NotifyChoices {
  return useSyncExternalStore(subscribe, () => choices);
}

export async function notifyChoices(): Promise<NotifyChoices> {
  await loaded;
  return choices;
}

/** Can this phone get these notifications at all? */
export function canNotify(kind: NotifyKind): boolean {
  if (Platform.OS === 'ios') return kind === 'reports';
  return Platform.OS === 'android' && (!!TEST_TOKEN || notificationsAvailable());
}

/** Allowed in the phone's own settings? */
export async function notifyAllowed(): Promise<boolean> {
  return (await Notifications.getPermissionsAsync()).granted;
}

/** Android shows its question only once a channel exists; the names are read in the phone's settings. */
async function makeChannels(): Promise<void> {
  if (Platform.OS !== 'android') return;
  for (const kind of ['reports', 'versions'] as const) {
    await Notifications.setNotificationChannelAsync(kind, {
      name: i18n.t(`notify.${kind}Channel`),
      importance: AndroidImportance.DEFAULT,
    });
  }
}

/**
 * The player said yes or no. A yes also needs the phone's permission: false
 * when that is refused. In Settings (`fromSettings`) a phone that no longer
 * asks opens its own page.
 */
export async function chooseNotify(kind: NotifyKind, on: boolean, fromSettings = false): Promise<boolean> {
  await loaded;
  if (on) {
    try {
      await makeChannels();
      let permission = await Notifications.getPermissionsAsync();
      if (!permission.granted && permission.canAskAgain) permission = await Notifications.requestPermissionsAsync();
      else if (!permission.granted && fromSettings) await Linking.openSettings();
      on = permission.granted;
    } catch {
      on = false;
    }
  }
  set({ ...choices, [kind]: on });
  await AsyncStorage.setItem(CHOICES_KEY, JSON.stringify(choices)).catch(() => {});
  void syncNotify();
  return on;
}

async function rpc(name: string, body: unknown): Promise<Response> {
  return fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: { apikey: SUPABASE_KEY, Authorization: `Bearer ${SUPABASE_KEY}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
}

let syncing: Promise<void> | null = null;
let again = false;

/** Tells the server what this phone wants. Without a network, at the next start. */
export function syncNotify(): Promise<void> {
  if (syncing) {
    again = true;
    return syncing;
  }
  syncing = (async () => {
    do {
      again = false;
      await sync().catch(() => {});
    } while (again);
    syncing = null;
  })();
  return syncing;
}

async function sync(): Promise<void> {
  await loaded;
  const saved = await AsyncStorage.getItem(SENT_KEY);
  const sent = saved ? (JSON.parse(saved) as { what: string; at: number }) : null;
  const allowed = (choices.reports || choices.versions) && (await notifyAllowed());
  if (!allowed) {
    // Off, or switched off in the phone's settings. Nothing to forget if nothing was ever sent.
    if (!sent) return;
    const res = await rpc('retrodex_push_set', { install_id: await installId(), device: {} });
    if (!res.ok) return;
    await AsyncStorage.removeItem(SENT_KEY);
    if (!TEST_TOKEN) await Notifications.unregisterForNotificationsAsync();
    return;
  }
  const wanted = {
    language: i18n.language.split('-')[0],
    utc_offset: -new Date().getTimezoneOffset(),
    app_version: Constants.expoConfig?.version,
    store: Platform.OS === 'ios' ? 'ios' : apkUpdatesAllowed() ? 'github' : 'play',
    reports: choices.reports === true,
    versions: choices.versions === true,
  };
  const what = JSON.stringify(wanted);
  if (sent?.what === what && Date.now() - sent.at < SEND_AGAIN_AFTER) return;
  const token = TEST_TOKEN ?? (await Notifications.getExpoPushTokenAsync()).data;
  const res = await rpc('retrodex_push_set', { install_id: await installId(), device: { ...wanted, token } });
  if (res.ok) await AsyncStorage.setItem(SENT_KEY, JSON.stringify({ what, at: Date.now() }));
}

/** The notice was read in the app: its notification is no longer needed. */
export function clearNotifications(): void {
  if (Platform.OS === 'ios' || notificationsAvailable()) void Notifications.dismissAllNotificationsAsync().catch(() => {});
}

// ---------- The question (components/notify-prompt.tsx) ----------

export type NotifyAsk = {
  kind: NotifyKind;
  /**
   * ask: our question, after a report. askOld: the same, for a report written
   * before 0.2.20. askError: the same, for an error the app sent by itself or
   * after a notice in the app. on / off: what happens now. told: only "thank you".
   */
  step: 'ask' | 'askOld' | 'askError' | 'on' | 'off' | 'told';
  /** Not an answer to what the player just did: update popups go first. */
  quiet: boolean;
  onDone?: () => void;
};

let ask: NotifyAsk | null = null;

function setAsk(next: NotifyAsk | null) {
  ask = next;
  listeners.forEach((l) => l());
}

export function useNotifyAsk(): NotifyAsk | null {
  return useSyncExternalStore(subscribe, () => ask);
}

/** A report was just sent: says thanks and, the first time, asks. */
export async function reportSent(onDone?: () => void): Promise<void> {
  await loaded;
  const kind = 'reports';
  let step: NotifyAsk['step'] = 'told';
  if (canNotify(kind)) {
    if (choices.reports === null) step = 'ask';
    else if (choices.reports && (await notifyAllowed().catch(() => false))) step = 'on';
  }
  setAsk({ kind, step, quiet: false, onDone });
}

/** Back in the Library after a game: one question at most, first about its errors. */
export async function askAfterGame(playedAWhile: boolean): Promise<void> {
  await askWaiting().catch(() => {});
  if (playedAWhile) await askAboutVersions();
}

/** Asks once about new versions. */
async function askAboutVersions(): Promise<void> {
  await loaded;
  if (!ask && choices.versions === null && canNotify('versions')) setAsk({ kind: 'versions', step: 'ask', quiet: true });
}

/** Asks once who may hear from us: a report or an error still open, or a notice not read yet. */
async function askWaiting(): Promise<void> {
  await loaded;
  if (ask || choices.reports !== null || !canNotify('reports') || (await AsyncStorage.getItem(ASKED_WAITING_KEY))) return;
  if (!(await isReportingEnabled())) return;
  const res = await rpc('retrodex_waiting', { install_id: await installId() });
  const waiting: unknown = res.ok ? await res.json() : null;
  // In the meantime the player may have written a report, which asks by itself.
  if ((waiting !== 'report' && waiting !== 'error') || ask || choices.reports !== null) return;
  setAsk({ kind: 'reports', step: waiting === 'report' ? 'askOld' : 'askError', quiet: true });
}

export async function answerAsk(yes: boolean): Promise<void> {
  if (!ask) return;
  const current = ask;
  const on = await chooseNotify(current.kind, yes);
  setAsk({ ...current, step: on ? 'on' : 'off', quiet: false });
}

export function closeAsk(): void {
  const done = ask?.onDone;
  // Only once closed: a box that never appeared (an iPhone with another one open) comes at the next start.
  if (ask?.step === 'askOld' || ask?.step === 'askError') void AsyncStorage.setItem(ASKED_WAITING_KEY, '1').catch(() => {});
  setAsk(null);
  // An iPhone shows nothing new while a box is closing.
  if (done) setTimeout(done, 400);
}

/** The next notification, and the names in the phone's settings, follow the language of the app. */
function languageChanged(): void {
  if (choices.reports || choices.versions) void makeChannels().then(syncNotify, () => {});
}

/**
 * Call once at start. `onOpen` is told what a notification is about when the
 * player taps it, or when it arrives with the app on screen: the app then
 * shows its own notice instead of the notification.
 */
export function startNotifications(onOpen: (kind: NotifyKind) => void): () => void {
  const open = (what: unknown) => {
    if (what === 'reports' || what === 'versions') onOpen(what);
  };
  void syncNotify();
  i18n.on('languageChanged', languageChanged);
  void askWaiting().catch(() => {});
  if (Platform.OS === 'android') {
    const check = () => open(takeOpenedNotification());
    check();
    const arrived = addNotificationListener(open);
    const sub = AppState.addEventListener('change', (state) => {
      if (state !== 'active') return;
      check();
      // Also after a visit to the phone's settings.
      void syncNotify();
    });
    return () => {
      i18n.off('languageChanged', languageChanged);
      arrived?.remove();
      sub.remove();
    };
  }
  const about = (n: Notifications.Notification) => n.request.content.data?.open;
  Notifications.setNotificationHandler({
    handleNotification: async () => ({
      shouldShowBanner: false,
      shouldShowList: false,
      shouldPlaySound: false,
      shouldSetBadge: false,
    }),
  });
  const last = Notifications.getLastNotificationResponse();
  if (last) {
    open(about(last.notification));
    Notifications.clearLastNotificationResponse();
  }
  const tapped = Notifications.addNotificationResponseReceivedListener((r) => open(about(r.notification)));
  const arrived = Notifications.addNotificationReceivedListener((n) => open(about(n)));
  const sub = AppState.addEventListener('change', (state) => state === 'active' && void syncNotify());
  return () => {
    i18n.off('languageChanged', languageChanged);
    tapped.remove();
    arrived.remove();
    sub.remove();
  };
}
