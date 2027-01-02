import Constants from 'expo-constants';
import { Image } from 'expo-image';
import { useFocusEffect } from 'expo-router';
import { useTranslation } from 'react-i18next';
import { useCallback, useEffect, useRef, useState, type ComponentRef } from 'react';
import { AccessibilityInfo, Animated, AppState, Platform, Pressable, StyleSheet, Switch, Text, View } from 'react-native';

import { canLookSubtitles, subtitlesMenuPage, canPlayUpright, canReportErrors, canSetUpPad, desktopBridge, getGamesDirectory, isEngineAvailable, isMac, openPadSetup, pictureFilter, pictureFilters, setPictureFilter } from '../../modules/retrodex-engine';

import { cloudAvailable, openAccount, openCloudList, useCloud } from '@/cloud/cloud';
import { PRIVACY_URL } from '@/cloud/config';
import { Button } from '@/components/button';
import { Card } from '@/components/card';
import { Screen, type ScreenHandle } from '@/components/screen';
import { COMPONENTS, CREDITS } from '@/constants/credits';
import { Colors, Fonts, Spacing } from '@/constants/theme';
import { LANGUAGES, type LanguagePreference } from '@/i18n';
import { useLanguage } from '@/i18n/language-context';
import { ApkBody, ElsewhereBody, PlayBody } from '@/components/update-prompt';
import { openGuide } from '@/components/welcome-guide';
import { checkNow, restartOnUpdate, useAppUpdates, useSmallUpdate } from '@/lib/app-updates';
import { openReviewPage, store } from '@/lib/review';
import { runningUpdate } from '@/lib/running-update';
import { useConsent } from '@/lib/consent';
import { isReportingEnabled, setReportingEnabled } from '@/lib/error-report';
import { isGamesUpright, setGamesUpright } from '@/lib/games-screen';
import { keyNames } from '@/lib/key-names';
import { openLink } from '@/lib/links';
import { canNotify, chooseNotify, notifyAllowed, useNotifyChoices, type NotifyKind } from '@/lib/notifications';
import { isOnlineEnabled, setOnlineEnabled, useOnlineCount } from '@/lib/online-players';
import { canReportSpeed, isSpeedReportEnabled, setSpeedReportEnabled } from '@/lib/speed-report';

const SOURCE_URL = 'https://github.com/nelloascioneweb/retrodex';

/** The picture filter of GBA and DS games, the same as in the menu of a game. */
function FilterCard() {
  const { t } = useTranslation();
  const [filters] = useState(pictureFilters);
  const [chosen, setChosen] = useState(pictureFilter);
  // It may have changed in a game since.
  useFocusEffect(useCallback(() => setChosen(pictureFilter()), []));
  if (filters.length === 0) return null;
  return (
    <>
      <Text style={styles.section}>{t('settings.filter')}</Text>
      <Card style={styles.list}>
        {filters.map((name, i) => (
          <Pressable
            key={name}
            accessibilityRole="radio"
            accessibilityState={{ checked: chosen === name }}
            onPress={() => {
              setPictureFilter(name);
              setChosen(name);
            }}
            style={[styles.row, i > 0 && styles.rowDivider]}>
            <View style={styles.shrink}>
              <Text style={styles.rowLabel}>{t(`settings.filters.${name}`)}</Text>
              <Text style={styles.folderBody}>{t(`settings.filters.${name}Note`)}</Text>
            </View>
            <View style={[styles.radio, chosen === name && styles.radioSelected]}>
              {chosen === name && <View style={styles.radioDot} />}
            </View>
          </Pressable>
        ))}
        <Text style={[styles.folderBody, styles.rowDivider, styles.listNote]}>{t('settings.filterBody')}</Text>
      </Card>
    </>
  );
}

/** The notifications this phone can get, each with its own switch. */
function NotifyCard() {
  const { t } = useTranslation();
  const choices = useNotifyChoices();
  const kinds = (['reports', 'versions'] as const).filter(canNotify);
  // They can also be turned off in the phone's own settings.
  const [allowed, setAllowed] = useState(false);
  useEffect(() => {
    const check = () => void notifyAllowed().then(setAllowed, () => {});
    check();
    const sub = AppState.addEventListener('change', (state) => state === 'active' && check());
    return () => sub.remove();
  }, [choices]);
  const toggle = (kind: NotifyKind, on: boolean) => void chooseNotify(kind, on, true);
  if (kinds.length === 0) return null;
  return (
    <>
      <Text style={styles.section}>{t('notify.section')}</Text>
      <Card>
        {kinds.map((kind, i) => (
          <View key={kind} style={i > 0 && [styles.rowDivider, styles.onlineSwitch]}>
            <View style={styles.switchRow}>
              <Text style={[styles.rowLabel, styles.onlineSwitchLabel]}>{t(`notify.${kind}Switch`)}</Text>
              <Switch
                accessibilityLabel={t(`notify.${kind}Switch`)}
                value={allowed && choices[kind] === true}
                onValueChange={(on) => toggle(kind, on)}
                trackColor={{ true: Colors.accent, false: Colors.border }}
                thumbColor={Colors.text}
              />
            </View>
            <Text style={styles.folderBody}>{t(`notify.${kind}Body`)}</Text>
          </View>
        ))}
      </Card>
    </>
  );
}

export default function SettingsScreen() {
  const { t, i18n } = useTranslation();
  const { preference, setPreference } = useLanguage();
  const [reports, setReports] = useState<boolean | null>(null);
  const [speed, setSpeed] = useState<boolean | null>(null);
  const [upright, setUpright] = useState<boolean | null>(null);
  const [expertOpen, setExpertOpen] = useState(false);
  const [languageOpen, setLanguageOpen] = useState(false);
  const consent = useConsent();

  useEffect(() => {
    isReportingEnabled().then(setReports);
    if (canReportSpeed()) isSpeedReportEnabled().then(setSpeed);
  }, [consent]);

  useEffect(() => {
    isGamesUpright().then(setUpright);
  }, []);

  // "Button and screen layout": the kinds of games to pick from, shown under the button.
  const [padKinds, setPadKinds] = useState(false);
  // They unfold at the bottom of the screen: the page scrolls to show them.
  const page = useRef<ScreenHandle>(null);
  const padKindsView = useRef<ComponentRef<typeof View>>(null);

  const chooseUpright = (value: boolean) => {
    setUpright(value);
    void setGamesUpright(value);
  };

  const toggleReports = (value: boolean) => {
    setReports(value);
    void setReportingEnabled(value);
  };

  const toggleSpeed = (value: boolean) => {
    setSpeed(value);
    void setSpeedReportEnabled(value);
  };

  const options: { value: LanguagePreference; name: string }[] = [
    { value: 'system', name: t(desktopBridge() ? 'cloud.languageWindows' : 'settings.languageSystem') },
    ...LANGUAGES.map((l) => ({ value: l.code, name: l.name })),
  ];
  // Closed: only the current choice; "Same as phone" also names the language in use.
  const inUse = LANGUAGES.find((l) => l.code === i18n.language)?.name;
  const currentLanguage =
    preference === 'system'
      ? [t(desktopBridge() ? 'cloud.languageWindows' : 'settings.languageSystem'), inUse].filter(Boolean).join(' · ')
      : (options.find((o) => o.value === preference)?.name ?? '');

  return (
    <Screen title={t('settings.title')} handle={page}>
      <OnlineCard />

      {cloudAvailable && <AccountCard />}
      {desktopBridge() && <KeysCard />}

      <Text style={styles.section}>{t('settings.language')}</Text>
      <Card style={styles.list}>
        <Pressable
          accessibilityRole="button"
          accessibilityLabel={t('settings.language')}
          accessibilityState={{ expanded: languageOpen }}
          onPress={() => setLanguageOpen((v) => !v)}
          style={styles.row}>
          <Text style={styles.rowLabel}>{currentLanguage}</Text>
          <Text style={styles.rowValue}>{languageOpen ? '▲' : '▼'}</Text>
        </Pressable>
        {languageOpen &&
          options.map((option) => {
            const selected = option.value === preference;
            return (
              <Pressable
                key={option.value}
                accessibilityRole="radio"
                accessibilityState={{ checked: selected }}
                onPress={() => {
                  setPreference(option.value);
                  setLanguageOpen(false);
                }}
                style={[styles.row, styles.rowDivider]}>
                <Text style={styles.rowLabel}>{option.name}</Text>
                <View style={[styles.radio, selected && styles.radioSelected]}>
                  {selected && <View style={styles.radioDot} />}
                </View>
              </Pressable>
            );
          })}
      </Card>

      {canPlayUpright() && upright !== null && (
        <>
          <Text style={styles.section}>{t('settings.gamesScreen')}</Text>
          <Card style={styles.list}>
            {[false, true].map((value) => (
              <Pressable
                key={String(value)}
                accessibilityRole="radio"
                accessibilityState={{ checked: upright === value }}
                onPress={() => chooseUpright(value)}
                style={[styles.row, value && styles.rowDivider]}>
                <Text style={styles.rowLabel}>{t(value ? 'settings.gamesUpright' : 'settings.gamesSideways')}</Text>
                <View style={[styles.radio, upright === value && styles.radioSelected]}>
                  {upright === value && <View style={styles.radioDot} />}
                </View>
              </Pressable>
            ))}
            <Text style={[styles.folderBody, styles.rowDivider, styles.listNote]}>{t('settings.gamesScreenBody')}</Text>
            {canSetUpPad() && (
              <View style={styles.padSetup}>
                <Button
                  label={t('settings.padSetup')}
                  variant={padKinds ? 'secondary' : 'primary'}
                  onPress={() => setPadKinds((open) => !open)}
                />
              </View>
            )}
            {padKinds && (
              <View ref={padKindsView} onLayout={() => page.current?.show(padKindsView.current)}>
                {(['rpg', 'gba', 'ds'] as const).map((kind) => (
                  <Pressable
                    key={kind}
                    accessibilityRole="button"
                    onPress={() => {
                      setPadKinds(false);
                      openPadSetup(kind, upright, i18n.language);
                    }}
                    style={[styles.row, styles.rowDivider]}>
                    <Text style={styles.rowLabel}>{t(`settings.padSetupKind.${kind}`)}</Text>
                    <Text style={styles.rowChevron}>›</Text>
                  </Pressable>
                ))}
              </View>
            )}
          </Card>
        </>
      )}

      <FilterCard />

      {canReportErrors() && reports !== null && (
        <>
          <Text style={styles.section}>{t('settings.reports')}</Text>
          <Card>
            <View style={styles.switchRow}>
              <Text style={styles.rowLabel}>{t('settings.reportsSend')}</Text>
              <Switch
                accessibilityLabel={t('settings.reportsSend')}
                value={reports}
                onValueChange={toggleReports}
                trackColor={{ true: Colors.accent, false: Colors.border }}
                thumbColor={Colors.text}
              />
            </View>
            <Text style={styles.folderBody}>{t('settings.reportsBody')}</Text>
            {speed !== null && (
              <>
                <View style={[styles.switchRow, styles.rowDivider, styles.onlineSwitch]}>
                  <Text style={[styles.rowLabel, styles.onlineSwitchLabel]}>{t('settings.speedSend')}</Text>
                  <Switch
                    accessibilityLabel={t('settings.speedSend')}
                    value={speed}
                    onValueChange={toggleSpeed}
                    trackColor={{ true: Colors.accent, false: Colors.border }}
                    thumbColor={Colors.text}
                  />
                </View>
                <Text style={styles.folderBody}>{t('settings.speedBody')}</Text>
              </>
            )}
          </Card>
        </>
      )}

      <NotifyCard />

      {canLookSubtitles() && (
        <>
          <Text style={styles.section}>{t('subtitles.title')}</Text>
          <Card>
            <Text style={styles.folderBody}>{t('subtitles.settingsBody') + (desktopBridge() ? ' ' + t('subtitles.key') : '')}</Text>
            <Button
              label={t('subtitles.look')}
              onPress={() => {
                const to = i18n.language.slice(0, 2);
                void subtitlesMenuPage(to === 'en' ? 'it' : 'en', to, true, true);
              }}
            />
          </Card>
        </>
      )}

      <Text style={styles.section}>{t('settings.help')}</Text>
      <Card style={styles.list}>
        <Pressable accessibilityRole="button" onPress={openGuide} style={styles.row}>
          <Text style={styles.rowLabel}>{t('settings.openGuide')}</Text>
          <Text style={styles.rowValue}>▶</Text>
        </Pressable>
      </Card>

      <Text style={styles.section}>{t('updates.section')}</Text>
      <UpdatesCard />

      <Text style={styles.section}>{t('settings.about')}</Text>
      <Card style={styles.list}>
        <InfoRow label={t('settings.license')} value="GPL v3" />
        {store() !== 'github' && (
          <Pressable onPress={openReviewPage} accessibilityRole="link">
            <InfoRow label={t('review.rate')} value={store() === 'apple' ? 'App Store ↗' : 'Google Play ↗'} divider link />
          </Pressable>
        )}
        <Pressable onPress={() => openLink(SOURCE_URL)} accessibilityRole="link">
          <InfoRow label={t('settings.sourceCode')} value="GitHub ↗" divider link />
        </Pressable>
        <Pressable onPress={() => openLink(PRIVACY_URL)} accessibilityRole="link">
          <InfoRow label={t('cloud.privacy')} value="↗" divider link />
        </Pressable>
        <ComponentsRows />
      </Card>
      {isEngineAvailable() && (
        <Card style={styles.list}>
          <Pressable
            accessibilityRole="button"
            accessibilityState={{ expanded: expertOpen }}
            onPress={() => setExpertOpen((v) => !v)}
            style={styles.row}>
            <Text style={styles.rowLabel}>{t('settings.expert')}</Text>
            <Text style={styles.rowValue}>{expertOpen ? '▲' : '▼'}</Text>
          </Pressable>
          {expertOpen && (
            <View style={[styles.rowDivider, styles.expertBody]}>
              <Text style={styles.expertTitle}>{t('settings.gamesFolder')}</Text>
              <Text style={styles.folderBody}>{t('settings.gamesFolderBody')}</Text>
              <Text style={styles.folderPath} selectable>
                {getGamesDirectory()}
              </Text>
            </View>
          )}
        </Card>
      )}

      <Text style={styles.disclaimer}>{t('settings.disclaimer')}</Text>

      <Credits />
    </Screen>
  );
}

/** The optional account of the cloud saves. */
function AccountCard() {
  const { t } = useTranslation();
  const { account, expired } = useCloud();
  const value = !account
    ? t('cloud.notConnected')
    : expired
      ? t('cloud.signInAgainShort')
      : account.provider === 'apple'
        ? 'Apple'
        : 'Google';
  return (
    <>
      <Text style={styles.section}>{t('cloud.section')}</Text>
      <Card style={styles.list}>
        <Pressable accessibilityRole="button" onPress={openAccount} style={styles.row}>
          <Text style={styles.rowLabel}>{t('cloud.account')}</Text>
          <Text style={styles.rowValue}>{value} ▶</Text>
        </Pressable>
        {account ? (
          <Pressable accessibilityRole="button" onPress={openCloudList} style={[styles.row, styles.rowDivider]}>
            <Text style={[styles.rowLabel, styles.shrink]}>{t('cloud.mySaves')}</Text>
            <Text style={styles.rowValue}>▶</Text>
          </Pressable>
        ) : (
          <Text style={[styles.folderBody, styles.accountHint]}>{t('cloud.optional')}</Text>
        )}
      </Card>
    </>
  );
}

/** Windows app: which keys play the games, or which buttons with a controller connected. */
function KeysCard() {
  const { t } = useTranslation();
  const [pad, setPad] = useState(false);
  useEffect(() => {
    const look = () => setPad(navigator.getGamepads?.().some((p) => p?.connected) ?? false);
    look();
    const timer = setInterval(look, 1500);
    return () => clearInterval(timer);
  }, []);
  const names = keyNames();
  const full = isMac() ? t('cloud.keysFullscreenKeys') : 'F11';
  // On the keyboard, who comes from the phone also reads the button they know.
  const known = (what: string, button: string) => (pad ? what : t('cloud.keysPhone', { what, button }));
  const rows: [string, string, string][] = [
    [t('cloud.keysMove'), t('cloud.keysArrows'), t('cloud.keysStick')],
    [known(t('cloud.keysConfirm'), 'A'), t('cloud.keysEnter'), 'A'],
    [known(t('cloud.keysCancel'), 'B'), t('cloud.keysEsc'), 'B'],
    [known(t('cloud.keysMenu'), 'X'), names.X, 'X / START'],
    [known(t('cloud.keysSpecial'), 'Y'), names.Y, 'Y'],
    [known(t('cloud.keysPages'), 'L, R'), `${names.L}, ${names.R}`, 'L1 / R1'],
    [known(t('cloud.keysItem'), 'SELECT'), names.SELECT, 'Back / Share'],
    [t('cloud.keysHelp'), isMac() ? 'Fn + F1' : 'F1', t('cloud.keysHelpPad')],
    // On a Mac F11 belongs to the system.
    [t('cloud.keysFullscreen'), full, full],
  ];
  return (
    <>
      <Text style={styles.section}>{t('cloud.keysSection')}</Text>
      <Card style={styles.list}>
        <InfoRow label={t('cloud.keysUsing')} value={t(pad ? 'cloud.keysPad' : 'cloud.keysKeyboard')} link />
        {rows.map(([what, key, button]) => (
          <InfoRow key={what} label={what} value={pad ? button : key} divider />
        ))}
      </Card>
      <Text style={styles.keysNote}>{t('cloud.keysHandheld')}</Text>
    </>
  );
}

const ONLINE_BLINK = [
  { toValue: 0.25, duration: 700 },
  { toValue: 1, duration: 700 },
];
const CURSOR_BLINK = [
  { toValue: 0, duration: 0, delay: 600 },
  { toValue: 1, duration: 0, delay: 400 },
];

/** An opacity that goes on and off, still for who turned the animations off. */
function useBlink(steps: { toValue: number; duration: number; delay?: number }[]) {
  const [blink] = useState(() => new Animated.Value(1));
  useEffect(() => {
    const loop = Animated.loop(
      Animated.sequence(steps.map((s) => Animated.timing(blink, { ...s, useNativeDriver: true }))),
    );
    let gone = false;
    AccessibilityInfo.isReduceMotionEnabled()
      .catch(() => false)
      .then((still) => !still && !gone && loop.start());
    return () => {
      gone = true;
      loop.stop();
    };
  }, [blink, steps]);
  return blink;
}

/** "Players online now": live counter for everyone + "count me too" switch. */
function OnlineCard() {
  const { t } = useTranslation();
  const state = useOnlineCount();
  const offline = state === 'offline';
  const count = offline ? null : state;
  const [enabled, setEnabled] = useState<boolean | null>(null);
  const blink = useBlink(ONLINE_BLINK);
  const consent = useConsent();

  useEffect(() => {
    isOnlineEnabled().then(setEnabled);
  }, [consent]);

  const toggle = (value: boolean) => {
    setEnabled(value);
    void setOnlineEnabled(value);
  };

  return (
    <>
      <Text style={styles.section}>{t('online.section')}</Text>
      <Card>
        <View style={styles.onlineTop}>
          <Animated.View style={[styles.onlineDot, { opacity: count ? blink : 0.25 }]} />
          <Text style={styles.onlineNumber}>{count ? count.online : '–'}</Text>
          <Text style={[styles.onlineLabel, offline && styles.onlineOffline]}>
            {count
              ? t('online.now', { count: count.online })
              : offline
                ? t('online.offline')
                : t('online.loading')}
          </Text>
        </View>
        {count !== null && count.online > 0 && (
          <Text style={styles.onlinePlaying}>▶ {t('online.playing', { count: count.playing })}</Text>
        )}
        {enabled !== null && (
          <View style={[styles.switchRow, styles.rowDivider, styles.onlineSwitch]}>
            <Text style={[styles.rowLabel, styles.onlineSwitchLabel]}>{t('online.countMe')}</Text>
            <Switch
              value={enabled}
              onValueChange={toggle}
              trackColor={{ true: Colors.accent, false: Colors.border }}
              thumbColor={Colors.text}
            />
          </View>
        )}
        <Text style={styles.folderBody}>{t('online.body')}</Text>
      </Card>
    </>
  );
}

/** What the app is made of, with authors and licences; closed until asked. */
function ComponentsRows() {
  const { t } = useTranslation();
  const [open, setOpen] = useState(false);
  const app = desktopBridge() ? 'desktop' : Platform.OS === 'ios' ? 'ios' : 'android';
  return (
    <>
      <Pressable
        accessibilityRole="button"
        accessibilityState={{ expanded: open }}
        onPress={() => setOpen((v) => !v)}
        style={[styles.row, styles.rowDivider]}>
        <Text style={[styles.rowLabel, styles.shrink]}>{t('settings.components')}</Text>
        <Text style={styles.rowValue}>{open ? '▲' : '▼'}</Text>
      </Pressable>
      {open &&
        COMPONENTS.map(({ group, items }) => (
          <View key={group}>
            <Text style={[styles.expertTitle, styles.rowDivider, styles.componentGroup]}>{t(group)}</Text>
            {items
              .filter((c) => !c.only || c.only.includes(app))
              .map((c) => (
                <Pressable
                  key={c.name}
                  accessibilityRole="link"
                  onPress={() => openLink(c.url)}
                  style={[styles.row, styles.component]}>
                  <View style={styles.shrink}>
                    <Text style={styles.componentName}>{c.name}</Text>
                    <Text style={styles.componentBy}>{`${c.by} · ${c.license}`}</Text>
                  </View>
                  <Text style={[styles.rowValue, styles.link]}>↗</Text>
                </Pressable>
              ))}
          </View>
        ))}
    </>
  );
}

/** End-of-game style credits roll at the bottom of Settings. */
function Credits() {
  const { t } = useTranslation();
  const blink = useBlink(CURSOR_BLINK);

  return (
    <View style={styles.creditsFrame}>
      <View style={styles.creditsInner}>
        {(['tl', 'tr', 'bl', 'br'] as const).map((c) => (
          <View key={c} style={[styles.corner, styles[c]]} />
        ))}
        <Image source={require('@/assets/images/logo-rounded.png')} style={styles.creditsLogo} />
        <Text style={styles.creditsTitle}>★ {t('settings.credits').toUpperCase()} ★</Text>
        <PixelDivider />
        {CREDITS.map((c) => (
          <View key={c.names[0]} style={styles.creditBlock}>
            {c.role !== '' && <Text style={styles.creditRole}>{t(c.role)}</Text>}
            {c.names.map((n, i) => (
              <Text key={n} style={i === 0 ? styles.creditName : styles.creditSub}>
                {n}
              </Text>
            ))}
          </View>
        ))}
        <PixelDivider />
        <Text style={styles.creditRole}>{t('settings.creditsThanks')}</Text>
        <Text style={styles.creditHeart}>♥</Text>
        <View style={styles.creditsEndRow}>
          <Animated.Text style={[styles.creditsCursor, { opacity: blink }]}>▶</Animated.Text>
          <Text style={styles.creditsEnd}>{t('settings.creditsEnd')}</Text>
        </View>
      </View>
    </View>
  );
}

function PixelDivider() {
  return (
    <View style={styles.divider}>
      {Array.from({ length: 9 }, (_, i) => (
        <View key={i} style={[styles.dividerDot, i % 2 === 1 && styles.dividerDotAlt]} />
      ))}
    </View>
  );
}

/** Installed version, running update and "Check for updates". */
function UpdatesCard() {
  const { t } = useTranslation();
  const { apk, apkDownload, play, playDownload, elsewhere, checking, checkResult } = useAppUpdates();
  const { pending: isUpdatePending } = useSmallUpdate();
  return (
    <Card style={styles.list}>
      <InfoRow label={t('settings.version')} value={Constants.expoConfig?.version ?? '-'} />
      <InfoRow label={t('settings.update')} value={updateLabel(t('settings.updateEmbedded'))} divider />
      <View style={[styles.rowDivider, styles.updatesBody]}>
        {apk ? (
          <ApkBody apk={apk} download={apkDownload} />
        ) : play ? (
          <PlayBody play={play} download={playDownload} />
        ) : elsewhere && !isUpdatePending ? (
          <ElsewhereBody apk={elsewhere} />
        ) : isUpdatePending ? (
          <>
            <Text style={styles.updatesStatus}>{t('updates.otaTitle')}</Text>
            <Text style={styles.folderBody}>{t('updates.otaBody')}</Text>
            <Button label={t('updates.restartNow')} onPress={restartOnUpdate} />
          </>
        ) : (
          <>
            {checkResult === 'upToDate' && <Text style={styles.updatesStatus}>✓ {t('updates.upToDate')}</Text>}
            {checkResult === 'error' && <Text style={styles.folderBody}>{t('updates.checkError')}</Text>}
            <Button
              label={checking ? t('updates.checking') : t('updates.checkNow')}
              variant="secondary"
              disabled={checking}
              onPress={() => void checkNow()}
            />
          </>
        )}
      </View>
    </Card>
  );
}

/** Which JS bundle is running: the one inside the app or a newer one (EAS Update, on a computer newer pages). */
function updateLabel(embedded: string): string {
  const update = runningUpdate();
  if (!update) return embedded;
  const date = update.created;
  const when = date
    ? `${date.getDate()}/${date.getMonth() + 1} ${String(date.getHours()).padStart(2, '0')}:${String(date.getMinutes()).padStart(2, '0')}`
    : '';
  return `${when} · ${update.id.slice(0, 8)}`.trim();
}

function InfoRow(props: { label: string; value: string; divider?: boolean; link?: boolean }) {
  return (
    <View style={[styles.row, props.divider && styles.rowDivider]}>
      <Text style={styles.rowLabel}>{props.label}</Text>
      <Text style={[styles.rowValue, props.link && styles.link]}>{props.value}</Text>
    </View>
  );
}

const styles = StyleSheet.create({
  section: {
    color: Colors.textSecondary,
    fontFamily: Fonts.labelBold,
    fontSize: 13,
    textTransform: 'uppercase',
    letterSpacing: 1,
    marginTop: Spacing.sm,
  },
  list: { paddingVertical: 0, gap: 0 },
  row: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    paddingVertical: Spacing.md,
    minHeight: 52,
  },
  rowDivider: { borderTopWidth: 1, borderTopColor: Colors.border },
  listNote: { paddingVertical: Spacing.sm + 4 },
  rowLabel: { color: Colors.text, fontSize: 16 },
  rowChevron: { color: Colors.textSecondary, fontSize: 20 },
  padSetup: { paddingBottom: Spacing.sm + 4 },
  rowValue: { color: Colors.textSecondary, fontSize: 16 },
  link: { color: Colors.accent },
  shrink: { flexShrink: 1, paddingRight: Spacing.sm },
  accountHint: { paddingBottom: Spacing.md },
  radio: {
    width: 22,
    height: 22,
    borderRadius: 4,
    borderWidth: 2,
    borderColor: Colors.textMuted,
    alignItems: 'center',
    justifyContent: 'center',
  },
  radioSelected: { borderColor: Colors.accent },
  radioDot: { width: 10, height: 10, backgroundColor: Colors.accent },
  onlineTop: { flexDirection: 'row', alignItems: 'center', gap: Spacing.sm },
  onlineDot: { width: 12, height: 12, backgroundColor: Colors.accent },
  onlineNumber: {
    color: Colors.text,
    fontFamily: Fonts.title,
    fontSize: 24,
    lineHeight: 32,
    textShadowColor: Colors.primaryStrong,
    textShadowOffset: { width: 2, height: 2 },
    textShadowRadius: 0,
  },
  onlineLabel: { color: Colors.accent, fontFamily: Fonts.labelBold, fontSize: 15, flexShrink: 1 },
  onlineOffline: { color: Colors.textSecondary },
  onlinePlaying: { color: Colors.textSecondary, fontFamily: Fonts.label, fontSize: 14 },
  onlineSwitch: { paddingTop: Spacing.sm },
  onlineSwitchLabel: { flexShrink: 1, paddingRight: Spacing.sm },
  switchRow: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between' },
  updatesBody: { paddingVertical: Spacing.md, gap: Spacing.md },
  updatesStatus: { color: Colors.accent, fontFamily: Fonts.labelBold, fontSize: 15, textAlign: 'center' },
  expertBody: { paddingVertical: Spacing.md, gap: Spacing.sm },
  expertTitle: { color: Colors.text, fontFamily: Fonts.labelBold, fontSize: 14 },
  componentGroup: { paddingTop: Spacing.md, paddingBottom: Spacing.xs },
  component: { paddingVertical: Spacing.xs, minHeight: 48 },
  componentName: { color: Colors.text, fontSize: 15 },
  componentBy: { color: Colors.textSecondary, fontSize: 13, lineHeight: 18 },
  folderBody: { color: Colors.textSecondary, fontSize: 14, lineHeight: 20 },
  folderPath: { color: Colors.text, fontSize: 13, fontFamily: 'monospace' },
  creditsFrame: {
    marginTop: Spacing.lg,
    marginBottom: Spacing.lg,
    borderWidth: 3,
    borderColor: Colors.primaryStrong,
    backgroundColor: Colors.silhouette,
    padding: 3,
  },
  creditsInner: {
    alignItems: 'center',
    gap: Spacing.lg,
    borderWidth: 2,
    borderColor: Colors.border,
    backgroundColor: Colors.surface,
    paddingVertical: Spacing.lg,
    paddingHorizontal: Spacing.md,
  },
  corner: { position: 'absolute', width: 6, height: 6, backgroundColor: Colors.accent },
  tl: { top: 4, left: 4 },
  tr: { top: 4, right: 4 },
  bl: { bottom: 4, left: 4 },
  br: { bottom: 4, right: 4 },
  creditsLogo: { width: 64, height: 64 },
  creditsTitle: { color: Colors.accent, fontFamily: Fonts.title, fontSize: 12, textAlign: 'center' },
  divider: { flexDirection: 'row', gap: 6 },
  dividerDot: { width: 6, height: 6, backgroundColor: Colors.primary },
  dividerDotAlt: { backgroundColor: Colors.border },
  creditBlock: { alignItems: 'center', gap: 6 },
  creditRole: {
    color: Colors.textSecondary,
    fontFamily: Fonts.label,
    fontSize: 13,
    textAlign: 'center',
    textTransform: 'uppercase',
  },
  creditName: {
    color: Colors.text,
    fontFamily: Fonts.title,
    fontSize: 13,
    lineHeight: 20,
    textAlign: 'center',
    textShadowColor: Colors.primaryStrong,
    textShadowOffset: { width: 2, height: 2 },
    textShadowRadius: 0,
  },
  creditSub: { color: Colors.textMuted, fontFamily: Fonts.label, fontSize: 12, textAlign: 'center' },
  creditHeart: { color: Colors.primary, fontFamily: Fonts.title, fontSize: 18 },
  creditsEndRow: { flexDirection: 'row', alignItems: 'center', gap: 8 },
  creditsCursor: { color: Colors.accent, fontFamily: Fonts.title, fontSize: 10 },
  creditsEnd: { color: Colors.accent, fontFamily: Fonts.labelBold, fontSize: 15 },
  keysNote: { color: Colors.textSecondary, fontSize: 13, lineHeight: 19 },
  disclaimer: { color: Colors.textMuted, fontSize: 13, lineHeight: 19, marginTop: Spacing.sm },
});
