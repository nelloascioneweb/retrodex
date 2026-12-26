import { Image } from 'expo-image';
import * as Linking from 'expo-linking';
import { router } from 'expo-router';
import type { TFunction } from 'i18next';
import { useEffect, useState, type ReactNode } from 'react';
import { useTranslation } from 'react-i18next';
import {
  Animated,
  Modal,
  Platform,
  Pressable,
  ScrollView,
  StyleSheet,
  Switch,
  Text,
  View,
} from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';


import {
  answerBehind,
  answerFound,
  answerOutside,
  openAccount,
  askDelete,
  askRestore,
  askSignOut,
  back,
  closeDialog,
  closePages,
  copyFirst,
  deleteAccount,
  deviceLabel,
  openCloudList,
  openVersions,
  pickCloud,
  pickLocal,
  pickMatch,
  restore,
  setAuto,
  signOut,
  skipCheck,
  stopBringing,
  startSignIn,
  stayWithMatch,
  stayWithMine,
  switchTo,
  tryOtherVersion,
  useCloud,
  inFuture,
  when,
  type CloudState,
  type Dialog,
  type Page,
} from '@/cloud/cloud';
import { PRIVACY_URL } from '@/cloud/config';
import type { Provider } from '@/cloud/core/api';
import { Button } from '@/components/button';
import { Card } from '@/components/card';
import { Colors, Fonts, Radius, Spacing } from '@/constants/theme';
import { useWideWindow } from '@/hooks/use-wide-window';

/** Everything about the cloud that opens on top of the app: pages, questions, short messages. */
export function CloudScreens() {
  const cloud = useCloud();
  const page = cloud.pages.at(-1);
  return (
    <>
      <Modal
        visible={!!page || !!cloud.dialog}
        transparent
        animationType="fade"
        onRequestClose={back}
        statusBarTranslucent>
        {page && (
          <PageFrame key={page.name} page={page}>
            {page.name === 'account' ? (
              <AccountPage cloud={cloud} />
            ) : page.name === 'cloud' ? (
              <CloudPage cloud={cloud} />
            ) : (
              <VersionsPage cloud={cloud} page={page} />
            )}
          </PageFrame>
        )}
        {cloud.dialog && <DialogBox dialog={cloud.dialog} />}
        {cloud.toast && <Toast text={cloud.toast} />}
      </Modal>
      {cloud.toast && !page && !cloud.dialog && <Toast text={cloud.toast} aboveTabs />}
    </>
  );
}

function PageFrame({ page, children }: { page: Page; children: ReactNode }) {
  const { t } = useTranslation();
  const insets = useSafeAreaInsets();
  const title =
    page.name === 'account'
      ? t('cloud.account')
      : page.name === 'cloud'
        ? t('cloud.listTitle')
        : t('cloud.versions');
  return (
    <View style={[styles.page, { paddingTop: insets.top }]}>
      <ScrollView
        contentContainerStyle={[styles.pageContent, { paddingBottom: insets.bottom + Spacing.xl }]}
        bounces={false}
        overScrollMode="never">
        <Pressable accessibilityRole="button" onPress={back} hitSlop={12} style={styles.backRow}>
          <Text style={styles.backText}>◀ {t('cloud.back')}</Text>
        </Pressable>
        <Text style={styles.pageTitle} accessibilityRole="header">
          {title}
        </Text>
        {children}
      </ScrollView>
    </View>
  );
}

// ---------- account ----------

function AccountPage({ cloud }: { cloud: CloudState }) {
  const { t } = useTranslation();
  if (!cloud.account)
    return (
      <>
        <Card>
          <Text style={styles.lead}>{t('cloud.intro')}</Text>
          <SignInButtons providers={cloud.providers} />
        </Card>
        <Card>
          <Text style={styles.body}>
            <Text style={styles.strong}>{t('cloud.optionalTitle')}</Text> {t('cloud.optionalText')}
          </Text>
          <Text style={styles.body}>
            <Text style={styles.strong}>{t('cloud.keepTitle')}</Text> {t('cloud.keepText')}
          </Text>
          <PrivacyLink />
        </Card>
      </>
    );
  const { provider, email } = cloud.account;
  const states = Object.values(cloud.games);
  const state = cloud.expired
    ? 'stateExpired'
    : !cloud.auto
      ? 'stateOff'
      : cloud.offline
        ? 'stateOffline'
        : states.includes('wait') || states.includes('pick')
          ? 'stateWait'
          : 'stateOk';
  return (
    <>
      {cloud.expired && (
        <Card style={styles.attention}>
          <Text style={styles.strong}>{t('cloud.expiredTitle')}</Text>
          <Text style={styles.body}>{t('cloud.expiredText')}</Text>
          <Button label={t('cloud.signInAgainShort')} onPress={() => void startSignIn(provider)} />
        </Card>
      )}
      <Card style={styles.list}>
        <Row label={NAMES[provider]} value={email ?? ''} />
        <View style={[styles.row, styles.divider]}>
          <Text style={styles.rowLabel}>{t('cloud.auto')}</Text>
          <Switch
            value={cloud.auto}
            onValueChange={(on) => void setAuto(on)}
            accessibilityLabel={t('cloud.auto')}
            trackColor={{ true: Colors.accent, false: Colors.border }}
            thumbColor={Colors.text}
          />
        </View>
        <Row label={t('cloud.state')} value={t(`cloud.${state}`)} divider />
        <Row label={t('cloud.mySaves')} value="▶" divider onPress={openCloudList} />
      </Card>
      <Card style={styles.list}>
        <Row label={t('cloud.signOut')} onPress={askSignOut} />
        <Row label={t('cloud.delete')} divider red onPress={askDelete} />
      </Card>
      <PrivacyLink />
    </>
  );
}

const NAMES: Record<Provider, string> = {
  google: 'Google',
  apple: 'Apple',
  dev: 'Test',
};

function PrivacyLink() {
  const { t } = useTranslation();
  return (
    <Pressable accessibilityRole="link" onPress={() => void Linking.openURL(PRIVACY_URL)} hitSlop={8}>
      <Text style={styles.link}>{t('cloud.privacy')} ↗</Text>
    </Pressable>
  );
}

/** On iPhone Apple goes first, as its rules ask. */
function SignInButtons({ providers }: { providers: Provider[] }) {
  const { t } = useTranslation();
  const order: Provider[] = Platform.OS === 'ios' ? ['apple', 'google', 'dev'] : ['google', 'apple', 'dev'];
  return (
    <View style={styles.buttons}>
      {order
        .filter((p) => providers.includes(p))
        .map((p) => (
          <Pressable
            key={p}
            accessibilityRole="button"
            onPress={() => void startSignIn(p)}
            style={({ pressed }) => [styles.provider, pressed && styles.pressed]}>
            {p !== 'dev' && (
              <Image
                source={
                  p === 'google'
                    ? require('@/assets/images/google.svg')
                    : require('@/assets/images/apple.svg')
                }
                style={styles.providerLogo}
                contentFit="contain"
              />
            )}
            <Text style={styles.providerText}>
              {p === 'google' ? t('cloud.withGoogle') : p === 'apple' ? t('cloud.withApple') : 'Test'}
            </Text>
          </Pressable>
        ))}
    </View>
  );
}

// ---------- saves in the cloud ----------

function CloudPage({ cloud }: { cloud: CloudState }) {
  const { t } = useTranslation();
  const saves = [...cloud.saves].sort((a, b) => b.savedAt - a.savedAt);
  if (!saves.length)
    return (
      <Card>
        <Text style={styles.body}>{t(cloud.offline ? 'cloud.listOffline' : 'cloud.listEmpty')}</Text>
      </Card>
    );
  const cards = saves.map((s) => {
    const place = cloud.places[s.slot];
    return (
      <Card key={s.slot} style={styles.list}>
        <View style={styles.save}>
          <Text style={styles.gameTitle}>{s.title}</Text>
          {!!s.label && <Text style={styles.body}>{t('cloud.version', { label: s.label })}</Text>}
          <Text style={styles.body}>
            {t('cloud.savedOn', {
              when: when(s.savedAt),
              device: deviceLabel(s),
            })}
          </Text>
          <PlayTime ms={s.playMs} />
          {!place && (
            <Text style={styles.hint}>{t('cloud.notHere')}</Text>
          )}
          {place === 'other' && <Text style={styles.hint}>{t('cloud.otherHere')}</Text>}
          {place === 'match' && <Text style={styles.hint}>{t('cloud.matchHint')}</Text>}
        </View>
        {place === 'match' && cloud.auto && !cloud.expired && (
          <Row label={t('cloud.matchPlay')} value="▶" divider onPress={() => void switchTo(s.slot)} />
        )}
        <Row
          label={t('cloud.versions')}
          value={`${s.old} ▶`}
          divider
          onPress={() => openVersions(s.slot, s.title)}
        />
      </Card>
    );
  });
  return (
    <>
      {cards}
      {saves.some((s) => s.system !== 'rgss') && <Text style={styles.body}>{t('cloud.statesNote')}</Text>}
    </>
  );
}

function VersionsPage({ cloud, page }: { cloud: CloudState; page: Extract<Page, { name: 'versions' }> }) {
  const { t } = useTranslation();
  const save = cloud.saves.find((s) => s.slot === page.slot);
  const list = cloud.versions;
  return (
    <>
      <View>
        <Text style={styles.gameTitle}>{page.title}</Text>
        {!!save?.label && <Text style={styles.body}>{t('cloud.version', { label: save.label })}</Text>}
      </View>
      {!list || !save ? (
        <Card>
          <Text style={styles.body}>{t(cloud.offline ? 'cloud.listOffline' : 'cloud.loading')}</Text>
        </Card>
      ) : (
        <>
          <Card style={styles.list}>
            {[save, ...[...list].sort((a, b) => b.savedAt - a.savedAt)].map((v, i) => (
              <View key={v.rev} style={[styles.row, i > 0 && styles.divider]}>
                <View style={styles.grow}>
                  <Text style={styles.rowLabel}>{when(v.savedAt)}</Text>
                  <Text style={styles.small}>
                    {deviceLabel(v)}
                    <PlayTime ms={v.playMs} inline />
                  </Text>
                </View>
                {v.rev === save.rev ? (
                  <Text style={styles.inUse}>{t('cloud.inUse')}</Text>
                ) : (
                  <Pressable accessibilityRole="button" hitSlop={10} onPress={() => askRestore(save, v)}>
                    <Text style={styles.link}>{t('cloud.restore')}</Text>
                  </Pressable>
                )}
              </View>
            ))}
          </Card>
          <Text style={styles.body}>{t(list.length ? 'cloud.versionsKeep' : 'cloud.versionsEmpty')}</Text>
        </>
      )}
    </>
  );
}

function PlayTime({ ms, inline }: { ms: number; inline?: boolean }) {
  const { t } = useTranslation();
  const minutes = Math.floor(ms / 60_000);
  if (minutes < 1) return null;
  const time = t('cloud.hours', {
    hours: Math.floor(minutes / 60),
    minutes: minutes % 60,
  });
  return inline ? ` · ${time}` : <Text style={styles.body}>{t('cloud.playTime', { time })}</Text>;
}

function Row(props: {
  label: string;
  value?: string;
  divider?: boolean;
  red?: boolean;
  onPress?: () => void;
}) {
  const content = (
    <>
      <Text style={[styles.rowLabel, props.red && styles.red]}>{props.label}</Text>
      {!!props.value && (
        <Text style={styles.rowValue} numberOfLines={1}>
          {props.value}
        </Text>
      )}
    </>
  );
  const style = [styles.row, props.divider && styles.divider];
  if (!props.onPress) return <View style={style}>{content}</View>;
  return (
    <Pressable
      accessibilityRole="button"
      onPress={props.onPress}
      style={({ pressed }) => [style, pressed && styles.pressed]}>
      {content}
    </Pressable>
  );
}

// ---------- questions ----------

function DialogBox({ dialog: d }: { dialog: Dialog }) {
  const { t } = useTranslation();
  let title = '';
  let body: ReactNode = null;
  switch (d.kind) {
    case 'busy':
      title = t(`cloud.${d.text}`);
      body = (
        <>
          <Dots />
          <Text style={[styles.body, styles.center]}>
            {d.text === 'copying' ? t('cloud.copyingText', { count: d.count ?? 1 }) : t(`cloud.${d.text}Text`)}
          </Text>
          {d.cancel && <TextButton label={t('cloud.cancel')} onPress={closeDialog} />}
        </>
      );
      break;
    case 'first': {
      const shown = d.games.slice(0, 4);
      const more = d.games.length - shown.length;
      title = t('cloud.firstTitle');
      body = (
        <>
          {shown.map((g) => (
            <Fact
              key={g.game.path}
              title={g.game.title}
              lines={[t('cloud.savedAt', { when: when(g.savedAt) })]}
            />
          ))}
          {more > 0 && <Text style={styles.body}>{t('cloud.andMore', { count: more })}</Text>}
          <Text style={styles.body}>{t('cloud.firstText')}</Text>
          <Button label={t('cloud.firstYes')} onPress={() => void copyFirst(true)} />
          <Button label={t('cloud.notNow')} variant="secondary" onPress={() => void copyFirst(false)} />
        </>
      );
      break;
    }
    case 'done':
      title = t('cloud.doneTitle');
      body = (
        <>
          {d.games.slice(0, 5).map((g) => (
            <Fact key={g.path} title={`✓ ${g.title}`} lines={[t('cloud.chipOk')]} />
          ))}
          <Text style={styles.body}>{t('cloud.doneText')}</Text>
          <Button
            label={t('cloud.toLibrary')}
            onPress={() => {
              closePages();
              router.navigate('/');
            }}
          />
        </>
      );
      break;
    case 'found':
      title = t('cloud.foundTitle', { title: d.game.title });
      body = (
        <>
          <Fact title={t('cloud.foundCloud')} lines={saveLines(t, d.cloud)} />
          {d.failed && <Text style={styles.body}>{t('cloud.foundFailed')}</Text>}
          <Button label={t('cloud.foundResume')} onPress={() => void answerFound(d.game, true)} />
          <Button
            label={t('cloud.foundNew')}
            variant="secondary"
            onPress={() => void answerFound(d.game, false)}
          />
          <Text style={styles.body}>{t('cloud.foundText')}</Text>
        </>
      );
      break;
    case 'behind':
      title = t('cloud.behindTitle');
      body = (
        <>
          <Fact title={t('cloud.inCloud')} lines={saveLines(t, d.cloud)} />
          <Text style={styles.body}>{t(d.note === 'failed' ? 'cloud.notWritten' : 'cloud.behindText')}</Text>
          <Button label={t('cloud.behindAgain')} onPress={() => void answerBehind(d.game, true)} />
          <Button
            label={t('cloud.behindStay')}
            variant="secondary"
            onPress={() => void answerBehind(d.game, false)}
          />
          <Text style={styles.body}>{t('cloud.behindSafe')}</Text>
        </>
      );
      break;
    case 'check':
      title = d.game.title;
      body = (
        <>
          <Dots />
          <Text style={[styles.body, styles.center]}>{t(d.bringing ? 'cloud.bringing' : 'cloud.checking')}</Text>
          <TextButton label={t(d.bringing ? 'cloud.cancel' : 'cloud.playNow')} onPress={() => (d.bringing ? stopBringing() : void skipCheck())} />
        </>
      );
      break;
    case 'match':
    case 'pick': {
      const match = d.kind === 'match';
      const localNewer = d.local.savedAt >= d.cloud.savedAt;
      // A date in the future: a clock was wrong, so nobody can say which one is newer.
      const known = !inFuture(d.local.savedAt) && !inFuture(d.cloud.savedAt);
      title = t('cloud.pickTitle', { title: d.game.title });
      body = (
        <>
          <Text style={styles.body}>{t(match ? 'cloud.matchText' : 'cloud.pickText')}</Text>
          <Choice
            title={t('cloud.thisDevice')}
            save={d.local}
            newest={known && localNewer}
            onPress={() => void (match ? stayWithMatch(d.game, d.cloud.slot) : pickLocal(d.game))}
          />
          <Choice
            title={t('cloud.cloudFrom', { device: deviceLabel(d.cloud) })}
            save={d.cloud}
            newest={known && !localNewer}
            onPress={() => void (match ? pickMatch(d.game, d.cloud.slot) : pickCloud(d.game))}
          />
          <Text style={styles.body}>{t(match ? 'cloud.matchSafe' : 'cloud.pickSafe')}</Text>
          <TextButton label={t('cloud.pickLater')} onPress={closeDialog} />
        </>
      );
      break;
    }
    case 'version':
      title = t('cloud.verTitle');
      body = (
        <>
          <Fact
            title={t('cloud.inCloud')}
            lines={[
              d.cloud.title,
              d.cloud.label ? t('cloud.version', { label: d.cloud.label }) : t('cloud.versionUnknown'),
              t('cloud.savedOn', {
                when: when(d.cloud.savedAt),
                device: deviceLabel(d.cloud),
              }),
            ]}
          />
          <Fact
            title={t('cloud.onDevice')}
            lines={[
              d.game.title,
              d.label ? t('cloud.version', { label: d.label }) : t('cloud.versionHere'),
              d.local ? t('cloud.savedAt', { when: when(d.local.savedAt) }) : t('cloud.noSave'),
            ]}
          />
          <Text style={styles.body}>{t('cloud.verText')}</Text>
          <Button
            label={t(d.local ? 'cloud.verStay' : 'cloud.verNew')}
            onPress={() => void stayWithMine(d.game, d.cloud.slot)}
          />
          <Button
            label={t('cloud.verForce')}
            variant="secondary"
            onPress={() => void tryOtherVersion(d.game, d.cloud.slot)}
          />
          <TextButton label={t('cloud.cancel')} onPress={closeDialog} />
        </>
      );
      break;
    case 'outside':
      title = t('cloud.outTitle', { title: d.game.title });
      body = (
        <>
          <Fact title={t('cloud.outSave')} lines={[t('cloud.savedAt', { when: when(d.savedAt) }), d.place]} />
          <Text style={styles.body}>{t(d.replaces ? 'cloud.outReplaces' : 'cloud.outText')}</Text>
          <Button
            label={t(d.from === 'play' ? 'cloud.outYes' : 'cloud.outTake')}
            onPress={() => void answerOutside(d.game, true, d.from === 'play')}
          />
          <Button
            label={t(d.from === 'asked' ? 'cloud.cancel' : 'cloud.verNew')}
            variant="secondary"
            onPress={d.from === 'asked' ? closeDialog : () => void answerOutside(d.game, false, d.from === 'play')}
          />
        </>
      );
      break;
    case 'broughtIn':
      title = t('cloud.outDone');
      body = (
        <>
          <Text style={styles.body}>
            {d.next === 'signIn'
              ? t('cloud.outSignIn')
              : d.next === 'inCloud'
                ? t('cloud.outInCloud')
                : d.next === 'later'
                  ? t('cloud.outLater')
                  : t('cloud.outHere')}
          </Text>
          {d.next === 'signIn' && (
            <Button
              label={t('cloud.outToPhone')}
              onPress={() => {
                closeDialog();
                openAccount();
              }}
            />
          )}
          <Button
            label={t('cloud.ok')}
            variant={d.next === 'signIn' ? 'secondary' : undefined}
            onPress={closeDialog}
          />
        </>
      );
      break;
    case 'restore':
      title = t('cloud.restoreTitle');
      body = (
        <>
          <Fact title={d.cloud.title} lines={saveLines(t, d.revision)} />
          <Text style={styles.body}>{t('cloud.restoreText')}</Text>
          <Button label={t('cloud.restore')} onPress={() => void restore(d.cloud, d.revision)} />
          <Button label={t('cloud.cancel')} variant="secondary" onPress={closeDialog} />
        </>
      );
      break;
    case 'signOut':
      title = t('cloud.signOutTitle');
      body = (
        <>
          <Text style={styles.body}>{t('cloud.signOutText')}</Text>
          <Button label={t('cloud.signOutYes')} onPress={() => void signOut()} />
          <Button label={t('cloud.cancel')} variant="secondary" onPress={closeDialog} />
        </>
      );
      break;
    case 'delete':
      title = t('cloud.deleteTitle');
      body = (
        <>
          <Text style={styles.body}>{t('cloud.deleteText')}</Text>
          <Text style={[styles.body, styles.strong]}>{t('cloud.deleteKeep')}</Text>
          <DeleteButton />
          <Button label={t('cloud.cancel')} variant="secondary" onPress={closeDialog} />
        </>
      );
      break;
    case 'info':
      title = d.title;
      body = (
        <>
          <Text style={styles.body}>{d.text}</Text>
          <Button label={t('cloud.ok')} onPress={closeDialog} />
        </>
      );
  }
  return (
    <View style={styles.overlay} accessibilityViewIsModal>
      <ScrollView contentContainerStyle={styles.overlayContent} bounces={false}>
        <View style={styles.box}>
          <Text style={styles.boxTitle} accessibilityRole="header">
            {title}
          </Text>
          {body}
        </View>
      </ScrollView>
    </View>
  );
}

function DeleteButton() {
  const { t } = useTranslation();
  const [busy, setBusy] = useState(false);
  return (
    <Pressable
      accessibilityRole="button"
      disabled={busy}
      onPress={() => {
        setBusy(true);
        void deleteAccount();
      }}
      style={({ pressed }) => [styles.redButton, (pressed || busy) && styles.pressed]}>
      <Text style={styles.redButtonText}>{t('cloud.delete')}</Text>
    </Pressable>
  );
}

type SaveInfo = {
  savedAt: number;
  playMs: number;
  device: string;
  platform: string;
};

/** "Saved yesterday at 21:30" / "iPhone · 12 h 30 min" */
function saveLines(t: TFunction, s: SaveInfo): string[] {
  const minutes = Math.floor(s.playMs / 60_000);
  const time =
    minutes > 0 &&
    t('cloud.hours', {
      hours: Math.floor(minutes / 60),
      minutes: minutes % 60,
    });
  return [t('cloud.savedAt', { when: when(s.savedAt) }), [deviceLabel(s), time].filter(Boolean).join(' · ')];
}

function Fact({ title, lines }: { title: string; lines: string[] }) {
  return (
    <View style={styles.fact}>
      <Text style={styles.factTitle}>{title}</Text>
      {lines.map((l) => (
        <Text key={l} style={styles.body}>
          {l}
        </Text>
      ))}
    </View>
  );
}

function Choice(props: {
  title: string;
  save: { savedAt: number; playMs: number };
  newest: boolean;
  onPress: () => void;
}) {
  const { t } = useTranslation();
  return (
    <Pressable
      accessibilityRole="button"
      onPress={props.onPress}
      style={({ pressed }) => [styles.choice, pressed && styles.pressed]}>
      <Text style={styles.factTitle}>{props.title}</Text>
      <Text style={styles.body}>{t('cloud.savedAt', { when: when(props.save.savedAt) })}</Text>
      <PlayTime ms={props.save.playMs} />
      {props.newest && <Text style={styles.newest}>{t('cloud.newest')}</Text>}
    </Pressable>
  );
}

function TextButton({ label, onPress }: { label: string; onPress: () => void }) {
  return (
    <Pressable accessibilityRole="button" onPress={onPress} style={styles.textButton}>
      <Text style={styles.textButtonLabel}>{label}</Text>
    </Pressable>
  );
}

/** Three squares that light up in turn. */
function Dots() {
  const [on, setOn] = useState(0);
  useEffect(() => {
    const timer = setInterval(() => setOn((x) => (x + 1) % 3), 300);
    return () => clearInterval(timer);
  }, []);
  return (
    <View style={styles.dots}>
      {[0, 1, 2].map((i) => (
        <View key={i} style={[styles.dot, i === on && styles.dotOn]} />
      ))}
    </View>
  );
}

function Toast({ text, aboveTabs }: { text: string; aboveTabs?: boolean }) {
  const insets = useSafeAreaInsets();
  const wide = useWideWindow();
  const [show] = useState(() => new Animated.Value(0));
  useEffect(() => {
    Animated.timing(show, {
      toValue: 1,
      duration: 180,
      useNativeDriver: true,
    }).start();
  }, [show]);
  return (
    <Animated.View
      pointerEvents="none"
      accessibilityLiveRegion="polite"
      style={[
        styles.toast,
        {
          opacity: show,
          bottom: insets.bottom + (aboveTabs && !wide ? 96 : Spacing.lg),
        },
        wide && styles.toastWide,
      ]}>
      <Text style={styles.toastText}>{text}</Text>
    </Animated.View>
  );
}

const RED = '#FF7A8A';

const styles = StyleSheet.create({
  page: { flex: 1, backgroundColor: Colors.background },
  pageContent: {
    padding: Spacing.lg,
    gap: Spacing.md,
    width: '100%',
    maxWidth: 640,
    alignSelf: 'center',
  },
  backRow: { alignSelf: 'flex-start', paddingVertical: Spacing.xs },
  backText: { color: Colors.accent, fontFamily: Fonts.label, fontSize: 14 },
  pageTitle: {
    color: Colors.text,
    fontFamily: Fonts.title,
    fontSize: 18,
    lineHeight: 26,
    includeFontPadding: false,
    marginBottom: Spacing.sm,
  },
  lead: { color: Colors.text, fontSize: 16, lineHeight: 23 },
  body: { color: Colors.textSecondary, fontSize: 15, lineHeight: 21 },
  small: { color: Colors.textSecondary, fontSize: 13, lineHeight: 19 },
  strong: { color: Colors.text, fontWeight: '700' },
  center: { textAlign: 'center' },
  hint: {
    color: Colors.accent,
    fontSize: 14,
    lineHeight: 20,
    marginTop: Spacing.xs,
  },
  link: { color: Colors.accent, fontSize: 15, fontWeight: '600' },
  attention: { borderColor: Colors.text },
  list: { paddingVertical: 0, gap: 0 },
  row: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    gap: Spacing.md,
    paddingVertical: Spacing.sm + 4,
    minHeight: 52,
  },
  divider: { borderTopWidth: 1, borderTopColor: Colors.border },
  rowLabel: { color: Colors.text, fontSize: 16, flexShrink: 1 },
  rowValue: { color: Colors.textSecondary, fontSize: 15, flexShrink: 1 },
  grow: { flex: 1 },
  red: { color: RED },
  inUse: { color: Colors.accent, fontFamily: Fonts.label, fontSize: 13 },
  save: { paddingVertical: Spacing.md, gap: 2 },
  gameTitle: {
    color: Colors.text,
    fontFamily: Fonts.labelBold,
    fontSize: 17,
    lineHeight: 24,
  },
  buttons: { gap: Spacing.sm + 2, marginTop: Spacing.sm },
  provider: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'center',
    gap: Spacing.sm + 2,
    backgroundColor: '#FFFFFF',
    borderRadius: Radius.md,
    paddingVertical: 14,
  },
  providerLogo: { width: 20, height: 20 },
  providerText: { color: '#1F1F1F', fontSize: 16, fontWeight: '600' },
  pressed: { opacity: 0.7 },
  overlay: { ...StyleSheet.absoluteFill, backgroundColor: 'rgba(7,5,26,0.72)' },
  overlayContent: {
    flexGrow: 1,
    justifyContent: 'center',
    padding: Spacing.lg,
  },
  box: {
    width: '100%',
    maxWidth: 460,
    alignSelf: 'center',
    backgroundColor: Colors.surface,
    borderRadius: Radius.lg,
    borderWidth: 2,
    borderColor: Colors.primary,
    padding: Spacing.lg,
    gap: Spacing.sm + 4,
  },
  boxTitle: {
    color: Colors.text,
    fontFamily: Fonts.labelBold,
    fontSize: 18,
    lineHeight: 25,
    textAlign: 'center',
    marginBottom: Spacing.xs,
  },
  fact: {
    backgroundColor: Colors.silhouette,
    borderRadius: Radius.sm,
    padding: Spacing.sm + 4,
    gap: 2,
  },
  factTitle: { color: Colors.text, fontSize: 15, fontWeight: '700' },
  choice: {
    backgroundColor: Colors.silhouette,
    borderRadius: Radius.md,
    borderWidth: 2,
    borderColor: Colors.accent,
    padding: Spacing.md,
    gap: 2,
  },
  newest: {
    color: Colors.accent,
    fontFamily: Fonts.label,
    fontSize: 13,
    marginTop: 2,
  },
  textButton: { alignItems: 'center', paddingVertical: Spacing.sm + 2 },
  textButtonLabel: { color: Colors.accent, fontSize: 16, fontWeight: '600' },
  redButton: {
    backgroundColor: RED,
    borderRadius: Radius.md,
    paddingVertical: Spacing.md - 2,
    alignItems: 'center',
    borderBottomWidth: 4,
    borderBottomColor: '#B34A5A',
  },
  redButtonText: {
    color: Colors.silhouette,
    fontFamily: Fonts.labelBold,
    fontSize: 16,
  },
  dots: {
    flexDirection: 'row',
    justifyContent: 'center',
    gap: Spacing.sm,
    paddingVertical: Spacing.sm,
  },
  dot: { width: 12, height: 12, backgroundColor: Colors.border },
  dotOn: { backgroundColor: Colors.accent },
  toast: {
    position: 'absolute',
    left: Spacing.lg,
    right: Spacing.lg,
    maxWidth: 520,
    alignSelf: 'center',
    backgroundColor: Colors.surfaceRaised,
    borderRadius: Radius.md,
    borderWidth: 1,
    borderColor: Colors.accent,
    paddingVertical: Spacing.sm + 4,
    paddingHorizontal: Spacing.md,
  },
  toastWide: { left: 'auto', maxWidth: 380 },
  toastText: {
    color: Colors.text,
    fontSize: 15,
    lineHeight: 21,
    textAlign: 'center',
  },
});
