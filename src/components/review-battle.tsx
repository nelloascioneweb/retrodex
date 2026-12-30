import { Image } from 'expo-image';
import { useEffect, useRef, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { AccessibilityInfo, Animated, AppState, Platform, StyleSheet, Text, useWindowDimensions, View } from 'react-native';

import { useCloud } from '@/cloud/cloud';
import { useGuideCovers } from '@/components/welcome-guide';
import { Colors, Fonts, Spacing } from '@/constants/theme';
import { useConsent } from '@/lib/consent';
import { askForStars, battleWon, notNow, openReviewPage, store, useDue, usePopupOpen, type Milestone } from '@/lib/review';

/** The Library settles first: covers, the message about the cloud. */
const WAIT = 2500;
const LOOT_FOR = 3000;
/** With a link to tap. */
const LOOT_FOR_LINK = 7000;

/** Width and height in dots, and the size of a dot on the screen. */
const ART = {
  5: {
    me: { source: require('@/assets/battle/dragon-5.png'), w: 20, h: 16, dot: 4.6 },
    foe: { source: require('@/assets/battle/foe-5.png'), w: 17, h: 9, dot: 3 },
  },
  25: {
    me: { source: require('@/assets/battle/dragon-25.png'), w: 25, h: 22, dot: 4.2 },
    foe: { source: require('@/assets/battle/foe-25.png'), w: 17, h: 15, dot: 3 },
  },
  100: {
    me: { source: require('@/assets/battle/dragon-100.png'), w: 35, h: 22, dot: 3.9 },
    foe: { source: require('@/assets/battle/foe-100.png'), w: 31, h: 17, dot: 2.7 },
  },
};
const STAR = require('@/assets/battle/star.png');

/** Meadow, sunset, night: far sky, near sky, far ground, ground, and the two stands. */
const PLACES = {
  5: ['#a9defc', '#d3f1ff', '#8ed46a', '#a5e07c', '#6bb84c', '#c4ee96'],
  25: ['#ffb27a', '#ffd49a', '#c98a4b', '#dba25e', '#b0713a', '#f2c07c'],
  100: ['#2a1b63', '#4a2f94', '#2f6d7b', '#3a7f92', '#25586a', '#6fc0cf'],
};

/** Middle (from the right), bottom, delay and dot size of each star that falls. */
const ONE_STAR = [[74, 78, 0, 4]];
const FIVE_STARS = [[74, 86, 0, 3], [104, 80, 120, 2.6], [44, 81, 220, 2.6], [90, 68, 340, 3], [58, 66, 460, 3]];

/** Moves in jumps, like the games. */
const steps = (n: number) => (t: number) => Math.min(1, Math.floor(t * n + 1e-6) / n);

type Props = {
  /** The Library is showing something else, or a game is on its way. */
  busy: boolean;
  /** Is the Library the page on the screen? */
  focused: boolean;
};

/**
 * Shows what lib/review has decided once nothing else is on the screen, and
 * goes away as soon as something is. A battle not seen to its end comes back
 * after another game.
 */
export function ReviewBattle({ busy, focused }: Props) {
  const due = useDue();
  const popup = usePopupOpen();
  const guide = useGuideCovers();
  const consent = useConsent();
  const { dialog, pages, toast } = useCloud();
  const [fight, setFight] = useState<Milestone | null>(null);
  const quiet = focused && !busy && !popup && !guide && consent === 'done' && !dialog && !pages.length && !toast;

  useEffect(() => {
    if (!due || !quiet) return;
    const timer = setTimeout(() => {
      if (AppState.currentState !== 'active') return notNow();
      if (due.battle) setFight(due.battle);
      else void askForStars();
    }, WAIT);
    const sub = AppState.addEventListener('change', (state) => state === 'background' && notNow());
    return () => {
      clearTimeout(timer);
      sub.remove();
      setFight(null);
    };
  }, [due, quiet]);

  if (!due || !quiet || !fight) return null;
  return (
    <Battle
      key={fight}
      milestone={fight}
      onWon={() => void battleWon(fight, due.ask)}
      onEnd={() => (due.ask ? void askForStars() : notNow())}
    />
  );
}

function Battle({ milestone, onWon, onEnd }: { milestone: Milestone; onWon: () => void; onEnd: () => void }) {
  const { t } = useTranslation();
  const [step, setStep] = useState<'attack' | 'hit' | 'loot'>('attack');
  const [a] = useState(() => ({
    card: new Animated.Value(0),
    lunge: new Animated.Value(0),
    fire: new Animated.Value(0),
    life: new Animated.Value(0.28),
    blink: new Animated.Value(1),
    fall: new Animated.Value(0),
  }));
  const done = useRef({ onWon, onEnd });
  useEffect(() => {
    done.current = { onWon, onEnd };
  });
  const link = store() === 'github';
  // A phone held sideways: at the side, and smaller if it would not fit.
  const { height } = useWindowDimensions();
  const low = height < 480;
  const size = low ? Math.min(1, (height - BOTTOM - 40) / 256) : 1;
  const { me, foe } = ART[milestone];
  const [farSky, sky, farGround, ground, stand, edge] = PLACES[milestone];
  const names = { me: t(`review.me${milestone}`), foe: t(`review.foe${milestone}`), move: t(`review.move${milestone}`) };
  // On iPhone the word "review" stays out: only Apple's own window may ask for one.
  const loot = t(link ? 'review.github' : store() === 'apple' ? 'review.star' : 'review.review', names);

  useEffect(() => {
    let live = true;
    let timer: ReturnType<typeof setTimeout> | undefined;
    const wait = (ms: number) => new Promise<void>((r) => (timer = setTimeout(r, ms)));
    const go = (value: Animated.Value, toValue: number, duration: number, jumps: number) =>
      Animated.timing(value, { toValue, duration, easing: steps(jumps), useNativeDriver: true });
    const play = async () => {
      if (await AccessibilityInfo.isReduceMotionEnabled().catch(() => false)) {
        a.card.setValue(1);
      } else {
        go(a.card, 1, 220, 5).start();
        await wait(700);
        if (!live) return;
        Animated.sequence([go(a.lunge, 1, 160, 2), go(a.lunge, 0, 160, 2)]).start();
        go(a.fire, 1, 320, 7).start();
        await wait(320);
        if (!live) return;
        setStep('hit');
        go(a.life, 0, 600, 10).start();
        Animated.loop(Animated.sequence([go(a.blink, 0, 70, 1), go(a.blink, 1, 70, 1)]), { iterations: 5 }).start();
        await wait(1100);
        if (!live) return;
        go(a.fall, 1, 400, 7).start();
        await wait(450);
      }
      if (!live) return;
      setStep('loot');
      await wait(link ? LOOT_FOR_LINK : LOOT_FOR);
      if (!live) return;
      done.current.onWon();
      go(a.card, 0, 220, 5).start();
      await wait(240);
      if (live) done.current.onEnd();
    };
    void play();
    return () => {
      live = false;
      clearTimeout(timer);
    };
  }, [a, link]);

  useEffect(() => {
    if (step === 'loot' && Platform.OS === 'ios') AccessibilityInfo.announceForAccessibility(loot);
  }, [step, loot]);

  const move = (v: Animated.Value, from: number, to: number) => v.interpolate({ inputRange: [0, 1], outputRange: [from, to] });
  return (
    <Animated.View
      // A tap on it does not reach the games below.
      onStartShouldSetResponder={() => true}
      style={[styles.card, low && styles.cardLow, { opacity: a.card, transform: [{ translateY: move(a.card, 60, 0) }, { scale: size }] }]}>
      <View style={styles.inner}>
        <View style={[styles.scene, { backgroundColor: ground }]} accessible={false} importantForAccessibility="no-hide-descendants" accessibilityElementsHidden>
          <View style={{ height: '22%', backgroundColor: farSky }} />
          <View style={{ height: '12%', backgroundColor: sky }} />
          <View style={{ height: '8%', backgroundColor: farGround }} />
          <View style={[styles.stand, styles.foeStand, { backgroundColor: stand, borderColor: edge }]} />
          <View style={[styles.stand, styles.meStand, { backgroundColor: stand, borderColor: edge }]} />
          {step !== 'loot' && (
            <Animated.View
              style={{
                position: 'absolute',
                right: 74 - (foe.w * foe.dot) / 2,
                bottom: 78,
                opacity: Animated.multiply(a.blink, move(a.fall, 1, 0)),
                transform: [{ translateY: move(a.fall, 0, 40) }],
              }}>
              <Image source={foe.source} style={{ width: foe.w * foe.dot, height: foe.h * foe.dot }} />
            </Animated.View>
          )}
          {step === 'loot' && (link ? FIVE_STARS : ONE_STAR).map((s) => <Star key={s[2]} at={s} />)}
          <Animated.View
            style={{
              position: 'absolute',
              left: 64 - (me.w * me.dot) / 2,
              bottom: -9,
              transform: [{ translateX: move(a.lunge, 0, 24) }, { translateY: move(a.lunge, 0, -12) }],
            }}>
            <Image source={me.source} style={{ width: me.w * me.dot, height: me.h * me.dot }} />
          </Animated.View>
          <Animated.View
            style={[
              styles.fire,
              {
                opacity: a.fire.interpolate({ inputRange: [0, 0.01, 0.99, 1], outputRange: [0, 1, 1, 0] }),
                transform: [{ translateX: move(a.fire, 0, 100) }, { translateY: move(a.fire, 0, -56) }],
              },
            ]}>
            <View style={styles.spark} />
            <View style={[styles.spark, styles.sparkFar]} />
            <View style={styles.flame} />
          </Animated.View>
          <View style={[styles.info, styles.foeInfo]}>
            <Text style={styles.name} maxFontSizeMultiplier={1} numberOfLines={1}>{names.foe}</Text>
            <Life value={a.life} still={step === 'loot'} />
          </View>
          <View style={[styles.info, styles.meInfo]}>
            <View style={styles.nameRow}>
              <Text style={styles.name} maxFontSizeMultiplier={1} numberOfLines={1}>{names.me}</Text>
              <Text style={styles.name} maxFontSizeMultiplier={1}>{t('review.level', { level: milestone })}</Text>
            </View>
            <Life value={0.8} />
          </View>
        </View>
        <Text style={styles.text} maxFontSizeMultiplier={1.2} accessibilityLiveRegion="polite">
          {step === 'attack' ? t('review.uses', names) : step === 'hit' ? t('review.hit') : loot}
          {step === 'loot' && link && ' '}
          {step === 'loot' && link && (
            <Text style={styles.link} accessibilityRole="link" onPress={openReviewPage}>
              {t('review.githubLink')}
            </Text>
          )}
        </Text>
      </View>
    </Animated.View>
  );
}

/** What is left of a life, from 0 to 1. */
function Life({ value, still }: { value: Animated.Value | number; still?: boolean }) {
  return (
    <View style={styles.life}>
      <Animated.View style={[styles.lifeLeft, { transform: [{ scaleX: still ? 0 : value }] }]} />
    </View>
  );
}

function Star({ at: [middle, bottom, delay, dot] }: { at: number[] }) {
  const [fall] = useState(() => new Animated.Value(0));
  useEffect(() => {
    const anim = Animated.timing(fall, { toValue: 1, duration: 400, delay, easing: steps(5), useNativeDriver: true });
    anim.start();
    return () => anim.stop();
  }, [fall, delay]);
  return (
    <Animated.View
      style={{
        position: 'absolute',
        right: middle - 4.5 * dot,
        bottom,
        transform: [{ translateY: fall.interpolate({ inputRange: [0, 0.7, 0.85, 1], outputRange: [-120, 3, -10, 0] }) }],
      }}>
      <Image source={STAR} style={{ width: 9 * dot, height: 10 * dot }} />
    </Animated.View>
  );
}

const INK = '#2b2350';
const PAPER = '#fdf8e4';

/** The tab bar of iPhone and iPad covers the end of the page. */
const BOTTOM = Platform.OS === 'ios' ? 96 : Spacing.sm;

const styles = StyleSheet.create({
  card: {
    position: 'absolute',
    bottom: BOTTOM,
    width: 330,
    maxWidth: '96%',
    alignSelf: 'center',
    borderWidth: 4,
    borderColor: Colors.primary,
    borderRadius: 6,
    backgroundColor: PAPER,
  },
  cardLow: { alignSelf: 'auto', right: Spacing.sm, transformOrigin: 'bottom right' },
  inner: { borderWidth: 3, borderColor: INK, padding: 5 },
  scene: { height: 164, overflow: 'hidden' },
  stand: { position: 'absolute', borderRadius: 999, borderTopWidth: 3 },
  foeStand: { width: 132, height: 30, right: 8, top: 66 },
  meStand: { width: 196, height: 52, left: -34, bottom: -20 },
  fire: { position: 'absolute', left: 104, top: 100, width: 26, height: 26 },
  flame: { width: 26, height: 26, borderWidth: 5, borderColor: '#ff9d3d', backgroundColor: '#fff1b8' },
  spark: { position: 'absolute', left: -9, top: 13, width: 18, height: 18, backgroundColor: '#ff7a3d' },
  sparkFar: { left: -18, top: 25, width: 10, height: 10, backgroundColor: '#ff5a3d' },
  info: {
    position: 'absolute',
    borderWidth: 3,
    borderColor: INK,
    borderRadius: 3,
    borderTopRightRadius: 9,
    borderBottomLeftRadius: 9,
    backgroundColor: PAPER,
    paddingHorizontal: 8,
    paddingTop: 2,
    paddingBottom: 6,
  },
  foeInfo: { left: 6, top: 8, width: 146 },
  meInfo: { right: 6, bottom: 8, width: 164 },
  nameRow: { flexDirection: 'row', justifyContent: 'space-between' },
  name: { color: INK, fontFamily: Fonts.story, fontSize: 20, lineHeight: 22, includeFontPadding: false },
  life: { height: 9, borderWidth: 2, borderColor: INK, backgroundColor: '#cfc7a8', marginTop: 2 },
  lifeLeft: { flex: 1, backgroundColor: '#35b552', transformOrigin: 'left' },
  text: {
    color: INK,
    fontFamily: Fonts.story,
    fontSize: 24,
    lineHeight: 27,
    minHeight: 64,
    paddingHorizontal: 8,
    paddingTop: 8,
  },
  link: { color: Colors.primaryStrong, textDecorationLine: 'underline' },
});
