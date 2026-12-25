import AsyncStorage from '@react-native-async-storage/async-storage';
import { Image } from 'expo-image';
import { useCallback, useEffect, useRef, useState, useSyncExternalStore, type ReactNode } from 'react';
import { useTranslation } from 'react-i18next';
import {
  AccessibilityInfo,
  Animated,
  Easing,
  Modal,
  Platform,
  Pressable,
  ScrollView,
  StyleSheet,
  Text,
  useWindowDimensions,
  View,
  type NativeScrollEvent,
  type ScrollViewInstance,
  type NativeSyntheticEvent,
} from 'react-native';

import { desktopBridge } from '../../modules/retrodex-engine';
import { CLOUD_URL } from '@/cloud/config';
import { Button } from '@/components/button';
import { Colors, Fonts, Radius, Spacing } from '@/constants/theme';
import { useWideWindow } from '@/hooks/use-wide-window';
import { keyNames } from '@/lib/key-names';

/**
 * First-run guide: a few swipeable pages that explain, for people who are
 * not used to apps like this, how to get a game into Retrodex and play it.
 * Shown once (remembered on the phone); Settings can open it again.
 */
const SEEN_KEY = 'retrodex.guide.seen';

const listeners = new Set<(open: boolean) => void>();
let guideOpen = false;
/** Not known yet (the phone is still reading if the guide was seen), open, or just closed. */
let covering = true;
let uncover: ReturnType<typeof setTimeout> | undefined;
const coverListeners = new Set<() => void>();

function setCovering(now: boolean) {
  covering = now;
  coverListeners.forEach((l) => l());
}

function setGuideOpen(open: boolean) {
  guideOpen = open;
  clearTimeout(uncover);
  if (open) setCovering(true);
  // An iPhone shows nothing new while the guide is closing.
  else uncover = setTimeout(() => setCovering(false), 600);
  listeners.forEach((l) => l(open));
}

/**
 * The other popups wait for the guide: an iPhone shows one at a time and
 * drops the second for good.
 */
export function useGuideCovers(): boolean {
  return useSyncExternalStore(
    (l) => {
      coverListeners.add(l);
      return () => coverListeners.delete(l);
    },
    () => covering,
  );
}

/** Opens the guide again (Settings → Guide). */
export function openGuide() {
  setGuideOpen(true);
}

type Page = 'welcome' | 'games' | 'download' | 'add' | 'play' | 'cloud' | 'devices' | 'help';
const PAGES: Page[] = ['welcome', 'games', 'download', 'add', 'play', ...(CLOUD_URL ? (['cloud', 'devices'] as const) : []), 'help'];

export function WelcomeGuide() {
  const { t } = useTranslation();
  const { width } = useWindowDimensions();
  const wide = useWideWindow();
  const [open, setOpen] = useState(guideOpen);
  const [page, setPage] = useState(0);
  const [still, setStill] = useState(false);
  const scroller = useRef<ScrollViewInstance>(null);

  useEffect(() => {
    // The pages are rebuilt each time the guide opens, so it starts again from the first.
    const onChange = (o: boolean) => {
      setOpen(o);
      if (o) setPage(0);
    };
    listeners.add(onChange);
    AsyncStorage.getItem(SEEN_KEY)
      .then((seen) => {
        if (!seen) setGuideOpen(true);
        else if (!guideOpen) setCovering(false);
      })
      .catch(() => setCovering(guideOpen));
    AccessibilityInfo.isReduceMotionEnabled()
      .then(setStill)
      .catch(() => {});
    return () => {
      listeners.delete(onChange);
    };
  }, []);

  const close = useCallback(() => {
    setGuideOpen(false);
    AsyncStorage.setItem(SEEN_KEY, '1').catch(() => {});
  }, []);

  const go = (i: number) => {
    const next = Math.max(0, Math.min(PAGES.length - 1, i));
    setPage(next);
    scroller.current?.scrollTo({ x: next * width, animated: !still });
  };

  const onScroll = (e: NativeSyntheticEvent<NativeScrollEvent>) => {
    const i = Math.round(e.nativeEvent.contentOffset.x / width);
    if (i !== page) setPage(i);
  };

  const last = page === PAGES.length - 1;

  return (
    <Modal visible={open} animationType="fade" onRequestClose={close} statusBarTranslucent>
      <View style={styles.root}>
        <View style={[styles.top, wide && styles.column]}>
          <View style={styles.dots} accessibilityLabel={`${page + 1} / ${PAGES.length}`}>
            {PAGES.map((p, i) => (
              <View key={p} style={[styles.dot, i === page && styles.dotOn]} />
            ))}
          </View>
          {!last && (
            <Pressable accessibilityRole="button" onPress={close} hitSlop={12} style={styles.skip}>
              <Text style={styles.skipText}>{t('guide.skip')}</Text>
            </Pressable>
          )}
        </View>

        <ScrollView
          ref={scroller}
          horizontal
          pagingEnabled
          showsHorizontalScrollIndicator={false}
          onMomentumScrollEnd={onScroll}
          style={styles.pager}>
          {PAGES.map((p, i) => (
            <ScrollView key={p} style={{ width }} contentContainerStyle={[styles.page, wide && styles.column]}>
              <GuidePage page={p} active={open && i === page} still={still} />
            </ScrollView>
          ))}
        </ScrollView>

        <View style={[styles.bottom, wide && styles.column]}>
          {page > 0 && (
            <View style={styles.backButton}>
              <Button label={t('guide.back')} variant="secondary" onPress={() => go(page - 1)} />
            </View>
          )}
          <View style={{ flex: 1 }}>
            <Button label={last ? t('guide.start') : t('guide.next')} onPress={last ? close : () => go(page + 1)} />
          </View>
        </View>
      </View>
    </Modal>
  );
}

/** One page: animated picture, title and text, which slide in when the page shows. */
function GuidePage({ page, active, still }: { page: Page; active: boolean; still: boolean }) {
  const { t } = useTranslation();
  const [enter] = useState(() => new Animated.Value(0));

  useEffect(() => {
    if (!active) {
      enter.setValue(still ? 1 : 0);
      return;
    }
    Animated.timing(enter, {
      toValue: 1,
      duration: still ? 0 : 450,
      easing: Easing.out(Easing.back(1.4)),
      useNativeDriver: true,
    }).start();
  }, [active, enter, still]);

  const rise = {
    opacity: enter,
    transform: [{ translateY: enter.interpolate({ inputRange: [0, 1], outputRange: [24, 0] }) }],
  };

  let art: ReactNode;
  let extra: ReactNode = null;
  if (page === 'welcome') art = <LogoArt active={active && !still} />;
  else if (page === 'help') {
    art = <FixArt active={active && !still} />;
    extra = (
      <>
        <Text style={styles.tip}>{t('guide.helpReport')}</Text>
        <Text style={styles.tip}>{t('guide.helpAgain')}</Text>
      </>
    );
  } else if (page === 'devices') {
    art = <DevicesArt active={active && !still} />;
    extra = <Text style={styles.tip}>{t('guide.devicesTip')}</Text>;
  } else if (page === 'games') {
    art = <TrophyArt active={active && !still} />;
  } else if (page === 'download') {
    art = <DownloadArt active={active && !still} />;
    extra = <Text style={styles.warn}>{t('guide.downloadWarn')}</Text>;
  } else if (page === 'add') {
    art = <AddArt active={active && !still} />;
    extra = <Text style={styles.tip}>{t('guide.addTip')}</Text>;
  } else if (page === 'cloud') {
    art = <CloudArt active={active && !still} />;
    extra = (
      <>
        <Text style={styles.tip}>{t('guide.cloudTip')}</Text>
        {desktopBridge() && <Text style={styles.tip}>{t('guide.cloudSearch')}</Text>}
      </>
    );
  } else {
    art = <PadArt active={active && !still} />;
    extra = (
      <>
        <View style={styles.tipBox}>
          {GAME_KEYS.map((k, i) => (
            <View key={k} style={styles.keyRow}>
              <View style={styles.keyCap}>
                <Text style={styles.keyCapText}>{shownKeys()[i]}</Text>
              </View>
              <Text style={styles.keyText}>{t(`guide.key${k}`)}</Text>
            </View>
          ))}
        </View>
        <Text style={styles.tip}>{t('guide.playTip')}</Text>
      </>
    );
  }

  return (
    <>
      <View style={styles.art}>{art}</View>
      <Animated.View style={[styles.text, rise]}>
        <Text style={styles.title}>{t(`guide.${page}Title`)}</Text>
        <Text style={styles.body}>{t(page === 'devices' && Platform.OS === 'ios' ? 'guide.devicesBodyIos' : `guide.${page}Body`)}</Text>
        {extra}
      </Animated.View>
    </>
  );
}

/** A looping 0 → 1 value while [active] (nothing moves otherwise). */
function useLoop(active: boolean, duration: number, bounce = false) {
  const [v] = useState(() => new Animated.Value(0));
  useEffect(() => {
    if (!active) {
      v.setValue(0);
      return;
    }
    const step = Animated.timing(v, {
      toValue: 1,
      duration,
      easing: Easing.inOut(Easing.quad),
      useNativeDriver: false,
    });
    const loop = Animated.loop(
      bounce
        ? Animated.sequence([step, Animated.timing(v, { toValue: 0, duration, easing: Easing.inOut(Easing.quad), useNativeDriver: false })])
        : Animated.sequence([step, Animated.delay(500), Animated.timing(v, { toValue: 0, duration: 0, useNativeDriver: false })]),
    );
    loop.start();
    return () => loop.stop();
  }, [active, bounce, duration, v]);
  return v;
}

function LogoArt({ active }: { active: boolean }) {
  const bob = useLoop(active, 900, true);
  return (
    <Animated.View
      style={{
        transform: [
          { translateY: bob.interpolate({ inputRange: [0, 1], outputRange: [6, -6] }) },
          { scale: bob.interpolate({ inputRange: [0, 1], outputRange: [1, 1.04] }) },
        ],
      }}>
      <Image source={require('@/assets/images/logo-rounded.png')} style={styles.logo} />
    </Animated.View>
  );
}

function TrophyArt({ active }: { active: boolean }) {
  const pulse = useLoop(active, 700, true);
  return (
    <Animated.Text
      style={[
        styles.bigGlyph,
        { transform: [{ scale: pulse.interpolate({ inputRange: [0, 1], outputRange: [1, 1.15] }) }] },
      ]}>
      ★
    </Animated.Text>
  );
}

function DownloadArt({ active }: { active: boolean }) {
  const { t } = useTranslation();
  const move = useLoop(active, 1400);
  return (
    <View style={styles.dlRow}>
      <Animated.View
        style={[
          styles.file,
          {
            transform: [
              { translateX: move.interpolate({ inputRange: [0, 0.7, 1], outputRange: [-20, 70, 70] }) },
              { scale: move.interpolate({ inputRange: [0, 0.7, 1], outputRange: [1, 0.55, 0.55] }) },
            ],
            opacity: move.interpolate({ inputRange: [0, 0.7, 0.85, 1], outputRange: [1, 1, 0, 0] }),
          },
        ]}>
        <Text style={styles.fileText}>.ZIP</Text>
      </Animated.View>
      <View style={styles.folder}>
        <View style={styles.folderTab} />
        <Text style={styles.folderText} numberOfLines={1} adjustsFontSizeToFit>
          {t('guide.downloadFolder')}
        </Text>
      </View>
    </View>
  );
}

function AddArt({ active }: { active: boolean }) {
  const { t } = useTranslation();
  const fill = useLoop(active, 2200);
  return (
    <View style={styles.mini}>
      <View style={styles.miniCard}>
        <Text style={styles.miniBadge}>1</Text>
        <Text style={styles.miniText}>{t('add.gameLabel')}</Text>
      </View>
      <View style={styles.miniCard}>
        <Text style={styles.miniBadge}>2</Text>
        <Text style={styles.miniText}>{t('add.patchLabel')}</Text>
      </View>
      <View style={styles.miniBar}>
        <Animated.View
          style={[
            styles.miniFill,
            { width: fill.interpolate({ inputRange: [0, 1], outputRange: ['6%', '100%'] }) },
          ]}
        />
      </View>
    </View>
  );
}

/** A save that goes from the phone to the computer, and back. */
function CloudArt({ active }: { active: boolean }) {
  const move = useLoop(active, 1800, true);
  return (
    <View style={styles.devices}>
      <View style={styles.phone}>
        <View style={styles.phoneScreen} />
      </View>
      <View style={styles.way}>
        <View style={styles.wayLine} />
        <Animated.View
          style={[
            styles.save,
            {
              left: move.interpolate({ inputRange: [0, 1], outputRange: ['0%', '82%'] }),
              transform: [{ translateY: move.interpolate({ inputRange: [0, 0.5, 1], outputRange: [0, -22, 0] }) }],
            },
          ]}
        />
      </View>
      <View style={styles.computer}>
        <View style={styles.computerScreen} />
        <View style={styles.computerFoot} />
      </View>
    </View>
  );
}

/** Phone, tablet and computer that light up in turn. */
function DevicesArt({ active }: { active: boolean }) {
  const turn = useLoop(active, 2400);
  const lit = (i: number) =>
    turn.interpolate({ inputRange: [0, i / 3, (i + 0.5) / 3, (i + 1) / 3, 1.01], outputRange: [0.2, 0.2, 1, 0.2, 0.2] });
  return (
    <View style={styles.devices}>
      <View style={styles.phone}>
        <Animated.View style={[styles.lit, { opacity: lit(0) }]} />
      </View>
      <View style={styles.tablet}>
        <Animated.View style={[styles.lit, { opacity: lit(1) }]} />
      </View>
      <View style={styles.computer}>
        <View style={styles.computerScreen}>
          <Animated.View style={[styles.lit, { opacity: lit(2) }]} />
        </View>
        <View style={styles.computerFoot} />
      </View>
    </View>
  );
}

/** An error that turns into a tick. */
function FixArt({ active }: { active: boolean }) {
  const fix = useLoop(active, 2000);
  const at = (from: number, to: number) =>
    fix.interpolate({ inputRange: [0, 0.4, 0.6, 1], outputRange: [from, from, to, to] });
  return (
    <View style={styles.fix}>
      <Animated.Text style={[styles.bigGlyph, styles.fixGlyph, styles.broken, { opacity: active ? at(1, 0) : 0 }]}>!</Animated.Text>
      <Animated.Text style={[styles.bigGlyph, styles.fixGlyph, { opacity: active ? at(0, 1) : 1 }]}>✓</Animated.Text>
    </View>
  );
}

const GAME_KEYS = ['A', 'B', 'X'] as const;

/** The same keys as the player finds them: on the screen of a phone, on the keyboard of a PC. */
function shownKeys(): readonly string[] {
  if (!desktopBridge()) return GAME_KEYS;
  const names = keyNames();
  return GAME_KEYS.map((button) => names[button]);
}

/** The on-screen pad with A, B and X lighting up in turn. */
function PadArt({ active }: { active: boolean }) {
  const turn = useLoop(active, 2400);
  const [confirm, back, menu] = shownKeys();
  const glow = (from: number) =>
    turn.interpolate({
      inputRange: [0, from, from + 0.12, from + 0.3, 1].map((x) => Math.min(1, x)),
      outputRange: [0, 0, 1, 0, 0],
      extrapolate: 'clamp',
    });
  const key = (label: string, pos: object, g: Animated.AnimatedInterpolation<number> | null) => (
    <View style={[styles.padKey, pos]}>
      {g && <Animated.View style={[StyleSheet.absoluteFill, styles.padGlow, { opacity: g }]} />}
      <Text style={styles.padKeyText}>{label}</Text>
    </View>
  );
  return (
    <View style={styles.pad}>
      <View style={styles.dpad}>
        <View style={[styles.dpadBar, { width: 26, height: 78, left: 26, top: 0 }]} />
        <View style={[styles.dpadBar, { width: 78, height: 26, left: 0, top: 26 }]} />
      </View>
      <View style={styles.abxy}>
        {key(menu, { left: 31, top: 0 }, glow(0.66))}
        {!desktopBridge() && key('Y', { left: 0, top: 31 }, null)}
        {key(confirm, { right: 0, top: 31 }, glow(0))}
        {key(back, { left: 31, bottom: 0 }, glow(0.33))}
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: Colors.background, paddingTop: 44, paddingBottom: 24 },
  /** A PC window: the text stays short enough to read. */
  column: { width: '100%', maxWidth: 720, alignSelf: 'center' },
  top: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    paddingHorizontal: Spacing.lg,
    minHeight: 48,
  },
  dots: { flexDirection: 'row', gap: 6 },
  dot: { width: 8, height: 8, backgroundColor: Colors.border },
  dotOn: { width: 22, backgroundColor: Colors.accent },
  skip: { padding: Spacing.sm },
  skipText: { color: Colors.textMuted, fontSize: 16, fontWeight: '600' },
  pager: { flex: 1 },
  page: { paddingHorizontal: Spacing.lg, paddingTop: Spacing.sm, paddingBottom: Spacing.lg, gap: Spacing.md },
  art: {
    height: 190,
    backgroundColor: Colors.silhouette,
    borderWidth: 2,
    borderColor: Colors.border,
    borderRadius: Radius.md,
    alignItems: 'center',
    justifyContent: 'center',
    overflow: 'hidden',
  },
  text: { gap: Spacing.sm + 2 },
  title: { color: Colors.text, fontFamily: Fonts.title, fontSize: 15, lineHeight: 24 },
  body: { color: Colors.textSecondary, fontSize: 16, lineHeight: 24 },
  warn: {
    backgroundColor: '#3A1F2E',
    borderWidth: 2,
    borderColor: '#FF8A8A',
    borderRadius: Radius.sm,
    padding: Spacing.sm + 2,
    color: '#FFD0D0',
    fontSize: 15,
    lineHeight: 21,
  },
  tip: {
    backgroundColor: Colors.surfaceRaised,
    borderRadius: Radius.sm,
    padding: Spacing.sm + 2,
    color: Colors.textSecondary,
    fontSize: 15,
    lineHeight: 21,
  },
  tipBox: { backgroundColor: Colors.surfaceRaised, borderRadius: Radius.sm, padding: Spacing.sm + 2, gap: Spacing.sm },
  keyRow: { flexDirection: 'row', alignItems: 'center', gap: Spacing.sm },
  keyCap: {
    width: 30,
    height: 30,
    borderRadius: 15,
    borderWidth: 2,
    borderColor: Colors.accent,
    alignItems: 'center',
    justifyContent: 'center',
  },
  keyCapText: { color: Colors.accent, fontFamily: Fonts.title, fontSize: 10, marginLeft: 2 },
  keyText: { color: Colors.text, fontSize: 15, flex: 1 },
  bottom: { flexDirection: 'row', gap: Spacing.sm, paddingHorizontal: Spacing.lg, paddingTop: Spacing.sm },
  backButton: { width: '46%', maxWidth: 170 },
  logo: { width: 150, height: 150 },
  bigGlyph: { color: Colors.accent, fontSize: 96, lineHeight: 110, fontFamily: Fonts.title },
  dlRow: { flexDirection: 'row', alignItems: 'center', gap: Spacing.lg },
  file: {
    width: 66,
    height: 82,
    backgroundColor: Colors.text,
    borderTopRightRadius: 16,
    alignItems: 'center',
    justifyContent: 'flex-end',
    paddingBottom: 10,
  },
  fileText: { color: Colors.primaryStrong, fontFamily: Fonts.labelBold, fontSize: 13 },
  folder: {
    width: 120,
    height: 80,
    backgroundColor: Colors.primary,
    borderRadius: 8,
    alignItems: 'center',
    justifyContent: 'center',
    paddingHorizontal: 6,
  },
  folderTab: {
    position: 'absolute',
    top: -12,
    left: 0,
    width: 48,
    height: 16,
    backgroundColor: Colors.primary,
    borderTopLeftRadius: 4,
    borderTopRightRadius: 4,
  },
  folderText: { color: Colors.text, fontFamily: Fonts.labelBold, fontSize: 12 },
  devices: { flexDirection: 'row', alignItems: 'center', gap: Spacing.sm },
  phone: { width: 50, height: 88, borderWidth: 4, borderColor: Colors.primary, borderRadius: 8, padding: 4 },
  phoneScreen: { flex: 1, backgroundColor: Colors.accent, opacity: 0.35 },
  tablet: { width: 66, height: 88, borderWidth: 4, borderColor: Colors.primary, borderRadius: 8, padding: 4 },
  lit: { flex: 1, backgroundColor: Colors.accent },
  fix: { width: 120, height: 110 },
  fixGlyph: { position: 'absolute', left: 0, right: 0, textAlign: 'center' },
  broken: { color: '#FF8A8A' },
  way: { width: 72, height: 60, justifyContent: 'center' },
  wayLine: { borderTopWidth: 3, borderColor: Colors.border, borderStyle: 'dashed' },
  save: { position: 'absolute', top: 22, width: 16, height: 16, backgroundColor: Colors.accent },
  computer: { alignItems: 'center' },
  computerScreen: {
    width: 104,
    height: 70,
    padding: 4,
    borderWidth: 4,
    borderColor: Colors.primary,
    borderRadius: 6,
    backgroundColor: Colors.surfaceRaised,
  },
  computerFoot: { width: 56, height: 10, backgroundColor: Colors.primary },
  mini: { width: '84%', gap: Spacing.sm },
  miniCard: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: Spacing.sm,
    backgroundColor: Colors.surface,
    borderWidth: 1,
    borderColor: Colors.border,
    borderRadius: Radius.sm,
    padding: Spacing.sm,
  },
  miniBadge: {
    width: 22,
    height: 22,
    borderWidth: 2,
    borderColor: Colors.accent,
    color: Colors.accent,
    fontFamily: Fonts.title,
    fontSize: 9,
    textAlign: 'center',
    lineHeight: 18,
  },
  miniText: { color: Colors.textSecondary, fontSize: 13 },
  miniBar: { height: 12, backgroundColor: Colors.border, borderRadius: 6, overflow: 'hidden' },
  miniFill: { height: '100%', backgroundColor: Colors.accent },
  pad: { flexDirection: 'row', justifyContent: 'space-between', alignItems: 'center', width: '100%', paddingHorizontal: 22 },
  dpad: { width: 78, height: 78 },
  dpadBar: { position: 'absolute', backgroundColor: '#2A2050', borderWidth: 2, borderColor: '#4A3C8A' },
  abxy: { width: 100, height: 100 },
  padKey: {
    position: 'absolute',
    width: 38,
    height: 38,
    borderRadius: 19,
    borderWidth: 2,
    borderColor: '#4A3C8A',
    backgroundColor: '#2A2050',
    alignItems: 'center',
    justifyContent: 'center',
    overflow: 'hidden',
  },
  padGlow: { backgroundColor: Colors.accent, borderRadius: 19 },
  padKeyText: { color: Colors.text, fontFamily: Fonts.title, fontSize: 10, marginLeft: 2 },
});
