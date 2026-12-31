import { Image } from 'expo-image';
import { LinearGradient } from 'expo-linear-gradient';
import { createContext, useContext, useEffect, useRef, useState, type ComponentRef, type ReactNode, type RefObject } from 'react';
import { useTranslation } from 'react-i18next';
import { Animated, Pressable, StyleSheet, Text, View, type StyleProp, type ViewStyle } from 'react-native';

import { GuideButton, Pic, RoomProvider, useRoom, type PictureName } from './kit';
import { ease, frames, NATIVE, useLoop } from './motion';
import type { AppView, Step, Target } from './steps';
import { GameCover } from '@/components/game-cover';
import { Colors, Fonts } from '@/constants/theme';

type AppStep = Extract<Step, { stage: 'app' }>;
type Place = ComponentRef<typeof View>;
const Wanted = createContext<{ want?: Target; go: () => void; place?: RefObject<Place | null> }>({ go: () => {} });

/** The app as the player will see it, in a frame: only the right place answers. */
export function PretendApp({ step, turn, wait, go }: { step: AppStep; turn: number; wait: number; go: () => void }) {
  const room = useRoom();
  const { w, h, wide, still } = room;
  // Where the scene is low, the pretend app gets smaller: the place to touch is always in sight.
  const k = Math.min(room.k, h / 390);
  const place = useRef<Place>(null);
  const stage = useRef<Place>(null);
  const [hand] = useState(() => new Animated.ValueXY({ x: w * 0.5, y: h * 0.7 }));
  const [seen] = useState(() => new Animated.Value(0));
  const poke = useLoop(1000, still, 0.5);

  useEffect(() => {
    seen.setValue(0);
    const timer = setTimeout(() => {
      stage.current?.measureInWindow((sx, sy) =>
        place.current?.measureInWindow((x, y, pw, ph) => {
          Animated.parallel([
            Animated.timing(hand, { toValue: { x: x - sx + pw * 0.6, y: y - sy + ph * 0.62 }, duration: still ? 0 : 450, easing: ease.inOut, useNativeDriver: NATIVE }),
            Animated.timing(seen, { toValue: 1, duration: still ? 0 : 300, useNativeDriver: NATIVE }),
          ]).start();
        }),
      );
    }, still ? 50 : wait);
    return () => clearTimeout(timer);
  }, [turn, w, h, wait, still, hand, seen]);

  const size = 44 * room.k;
  return (
    <View ref={stage} collapsable={false} style={StyleSheet.absoluteFill}>
      <RoomProvider value={{ ...room, k }}>
        <Wanted.Provider value={{ want: step.want, go, place }}>
          <View
            style={{
              position: 'absolute',
              top: 0,
              bottom: 32 * room.k,
              left: wide ? w * 0.09 : 12 * room.k,
              right: wide ? w * 0.09 : 12 * room.k,
              borderWidth: 4 * room.k,
              borderColor: Colors.silhouette,
              borderRadius: 18 * room.k,
              backgroundColor: Colors.background,
              overflow: 'hidden',
              flexDirection: wide ? 'row-reverse' : 'column',
            }}>
            <Page key={step.view.page} view={step.view} k={k} />
            <Tabs page={step.view.page} k={k} />
            {step.view.over && <Over key={step.view.over} view={step.view} k={k} />}
          </View>
        </Wanted.Provider>
      </RoomProvider>
      <Animated.View pointerEvents="none" style={{ position: 'absolute', left: -size * 0.32, top: -size * 0.1, opacity: seen, transform: [{ translateX: hand.x }, { translateY: hand.y }] }}>
        <Animated.View style={{ transform: [{ translateY: frames(poke, [[0, 9], [0.5, 0], [1, 9]]) }] }}>
          <Pic name="hand" h={size} />
        </Animated.View>
      </Animated.View>
    </View>
  );
}

/** Something that can be the place to touch: then it answers, and a ring says so. */
function Spot({ id, label, round, style, children }: { id: Target; label: string; round: number; style?: StyleProp<ViewStyle>; children: ReactNode }) {
  const { want, go, place } = useContext(Wanted);
  if (want !== id) return <View style={style}>{children}</View>;
  return (
    <Pressable ref={place} accessibilityRole="button" accessibilityLabel={label} testID="guide-target" onPress={go} style={[style, { zIndex: 1 }]}>
      {children}
      <Ring round={round} />
    </Pressable>
  );
}

function Ring({ round }: { round: number }) {
  const { still } = useRoom();
  const v = useLoop(1200, still);
  return (
    <Animated.View
      pointerEvents="none"
      style={{
        position: 'absolute', top: -5, bottom: -5, left: -5, right: -5, borderWidth: 3, borderColor: Colors.accent, borderRadius: round + 5,
        opacity: frames(v, [[0, 1], [1, 0]]),
        transform: [{ scaleX: frames(v, [[0, 1], [1, 1.07]]) }, { scaleY: frames(v, [[0, 1], [1, 1.25]]) }],
      }}
    />
  );
}

const bodyText = (k: number, size: number, color: string = Colors.text) => ({ color, fontSize: size * k, lineHeight: size * k * 1.25 });

function Page({ view, k }: { view: AppView; k: number }) {
  const { t } = useTranslation();
  const { wide } = useRoom();
  const { page, game, patch } = view;
  const title = page === 'add' ? t('add.title') : page === 'set' ? t('settings.title') : t('library.title');
  // Filled boxes need the room of the title.
  const tight = !wide && !!game;
  return (
    <View style={{ flex: 1, paddingHorizontal: (wide ? 24 : 12) * k, paddingVertical: (wide ? 18 : 10) * k, gap: 8 * k, overflow: 'hidden' }}>
      {!tight && (
        <View style={{ flexDirection: 'row', alignItems: 'center', gap: 9 * k }}>
          <Image source={require('@/assets/images/logo-rounded.png')} style={{ width: 30 * k, height: 30 * k }} />
          <Text maxFontSizeMultiplier={1} numberOfLines={1} style={{ flexShrink: 1, fontFamily: Fonts.story, fontSize: 26 * k, color: Colors.text }}>{title}</Text>
          {page === 'lib' && (
            <Text maxFontSizeMultiplier={1} style={{ marginLeft: 'auto', fontFamily: Fonts.labelBold, fontSize: 12 * k, color: Colors.textSecondary }}>
              {t('library.gameCount', { count: 1 })}
            </Text>
          )}
        </View>
      )}
      {page === 'empty' && (
        <View style={{ flex: 1, alignItems: 'center', justifyContent: 'center', gap: 10 * k }}>
          <Pic name="cart" w={74 * k} style={{ opacity: 0.6 }} />
          <Text maxFontSizeMultiplier={1} style={{ fontFamily: Fonts.story, fontSize: 27 * k, color: Colors.text, textAlign: 'center' }}>{t('library.emptyTitle')}</Text>
        </View>
      )}
      {page === 'lib' && <Hero k={k} />}
      {page === 'add' && (
        <>
          <View style={{ flexDirection: wide ? 'row' : 'column', gap: 9 * k }}>
            <Box n={1} title={t('add.gameLabel')} hint={t('add.gameHint')} file={game ? t('guide.gameFile') : undefined} id="pick1" main k={k} tight={tight} />
            <Box n={2} title={t('add.patchLabel')} hint={t('add.optional')} file={patch ? t('guide.patchFile') : undefined} id="pick2" main={!!game} k={k} tight={tight} />
          </View>
          {game && patch && (
            <Spot id="import" label={t('add.import')} round={14 * k}>
              <GuideButton label={t('add.import')} size={15} height={44} />
            </Spot>
          )}
        </>
      )}
      {page === 'set' && (
        <>
          <Section k={k}>{t('settings.help')}</Section>
          <Row k={k} label={t('settings.openGuide')} value="▶" />
          <Section k={k}>{t('updates.section')}</Section>
          <Row k={k} label={t('updates.checkNow')} value="▶" />
        </>
      )}
    </View>
  );
}

const Section = ({ children, k }: { children: string; k: number }) => (
  <Text maxFontSizeMultiplier={1} style={{ fontFamily: Fonts.labelBold, fontSize: 13 * k, color: Colors.textSecondary, marginTop: 4 * k }}>{children}</Text>
);
const Row = ({ label, value, k }: { label: string; value: string; k: number }) => (
  <View style={{ flexDirection: 'row', justifyContent: 'space-between', backgroundColor: Colors.surface, borderWidth: 1, borderColor: Colors.border, borderRadius: 14 * k, padding: 12 * k }}>
    <Text maxFontSizeMultiplier={1} style={bodyText(k, 15)}>{label}</Text>
    <Text maxFontSizeMultiplier={1} style={bodyText(k, 15, Colors.textSecondary)}>{value}</Text>
  </View>
);

function Hero({ k }: { k: number }) {
  const { t } = useTranslation();
  return (
    <View style={{ flexGrow: 0, flexShrink: 1, flexBasis: 290 * k, minHeight: 170 * k, borderWidth: 2, borderColor: Colors.border, borderRadius: 16 * k, overflow: 'hidden', justifyContent: 'flex-end', padding: 12 * k }}>
      <GameCover seed={t('guide.game')} style={StyleSheet.absoluteFill as ViewStyle} />
      <LinearGradient colors={['rgba(15,10,36,0)', 'rgba(15,10,36,0.95)']} style={StyleSheet.absoluteFill} />
      <Text maxFontSizeMultiplier={1} style={{ fontFamily: Fonts.labelBold, fontSize: 12 * k, color: Colors.accent }}>{t('library.readyToPlay')}</Text>
      <Text maxFontSizeMultiplier={1} style={[bodyText(k, 23), { fontWeight: '700' }]}>{t('guide.game')}</Text>
      <Text maxFontSizeMultiplier={1} style={[bodyText(k, 14, Colors.textSecondary), { marginBottom: 10 * k }]}>{t('library.neverPlayed')}</Text>
      <View style={{ flexDirection: 'row', gap: 12 * k }}>
        <Spot id="play" label={t('library.play')} round={14 * k} style={{ flex: 1 }}>
          <GuideButton label={`▶ ${t('library.play')}`} size={15} height={44} />
        </Spot>
        <Spot id="more" label={t('library.options')} round={14 * k} style={{ width: 54 * k }}>
          <GuideButton second label="⋯" size={22} height={44} textStyle={{ fontFamily: undefined, fontWeight: '700' }} />
        </Spot>
      </View>
    </View>
  );
}

function Box({ n, title, hint, file, id, main, k, tight }: { n: 1 | 2; title: string; hint: string; file?: string; id: Target; main: boolean; k: number; tight: boolean }) {
  const { t } = useTranslation();
  const { wide } = useRoom();
  const badge = (tight ? 24 : 30) * k;
  return (
    <View style={{ flex: wide ? 1 : undefined, gap: (tight ? 5 : 8) * k, backgroundColor: Colors.surface, borderWidth: 1, borderColor: Colors.border, borderRadius: 14 * k, paddingHorizontal: 12 * k, paddingVertical: (tight ? 8 : 10) * k }}>
      <View style={{ flexDirection: 'row', alignItems: 'center', gap: 10 * k }}>
        <View style={{ width: badge, height: badge, borderWidth: 2, borderColor: Colors.accent, borderRadius: 7 * k, alignItems: 'center', justifyContent: 'center' }}>
          <Text maxFontSizeMultiplier={1} style={{ fontFamily: Fonts.title, fontSize: 11 * k, lineHeight: 16 * k, color: Colors.accent }}>{n}</Text>
        </View>
        <View style={{ flex: 1 }}>
          <Text maxFontSizeMultiplier={1} numberOfLines={1} style={[bodyText(k, tight ? 14 : 16), { fontWeight: '700' }]}>{title}</Text>
          {!tight && <Text maxFontSizeMultiplier={1} numberOfLines={1} style={bodyText(k, 13, Colors.textSecondary)}>{hint}</Text>}
        </View>
      </View>
      {file ? (
        <View style={{ flexDirection: 'row', alignItems: 'center', gap: 8 * k, minHeight: (tight ? 32 : 44) * k, backgroundColor: Colors.silhouette, borderRadius: 8 * k, paddingHorizontal: 9 * k }}>
          <Pic name={n === 1 ? 'game' : 'patch'} h={24 * k} />
          <Text maxFontSizeMultiplier={1} numberOfLines={1} style={[bodyText(k, 14), { flex: 1, fontWeight: '600' }]}>{file}</Text>
        </View>
      ) : (
        <Spot id={id} label={t('add.choose')} round={14 * k}>
          <GuideButton second={!main} label={t('add.choose')} size={15} height={44} />
        </Spot>
      )}
    </View>
  );
}

function Tabs({ page, k }: { page: AppView['page']; k: number }) {
  const { t } = useTranslation();
  const { wide } = useRoom();
  const tab = (name: 'library' | 'add' | 'settings', on: boolean) => {
    const label = (
      <View style={{ minHeight: 42 * k, justifyContent: 'center', paddingHorizontal: 12 * k, borderRadius: 99, backgroundColor: on ? Colors.surfaceRaised : undefined }}>
        <Text maxFontSizeMultiplier={1} numberOfLines={1} style={{ color: on ? Colors.text : Colors.textMuted, fontWeight: '600', fontSize: 14 * k }}>{t(`tabs.${name}`)}</Text>
      </View>
    );
    return name === 'add' ? <Spot id="tab-add" label={t('tabs.add')} round={21 * k}>{label}</Spot> : label;
  };
  return (
    <View
      style={
        wide
          ? { width: 170 * k, gap: 6 * k, paddingVertical: 16 * k, paddingHorizontal: 12 * k, backgroundColor: Colors.surface, borderRightWidth: 1, borderRightColor: Colors.border }
          : { flexDirection: 'row', justifyContent: 'space-around', padding: 6 * k, backgroundColor: Colors.surface, borderTopWidth: 1, borderTopColor: Colors.border }
      }>
      {tab('library', page === 'empty' || page === 'lib')}
      {tab('add', page === 'add')}
      {tab('settings', page === 'set')}
    </View>
  );
}

/** What opens over the page: the files of the phone, the menu of the game, the update. */
function Over({ view, k }: { view: AppView; k: number }) {
  const { t } = useTranslation();
  const { wide, still, h } = useRoom();
  const { want } = useContext(Wanted);
  const [v] = useState(() => new Animated.Value(still ? 1 : 0));
  useEffect(() => {
    const move = Animated.timing(v, { toValue: 1, duration: 400, easing: ease.linear, useNativeDriver: NATIVE });
    move.start();
    return () => move.stop();
  }, [v]);
  const row = (label: string, pic?: PictureName, size?: string) => (
    <View key={label} style={{ flexDirection: 'row', alignItems: 'center', gap: 10 * k, minHeight: (wide ? 34 : 38) * k, paddingVertical: 5 * k, paddingHorizontal: 12 * k }}>
      {pic && <Pic name={pic} w={24 * k} />}
      <Text maxFontSizeMultiplier={1} numberOfLines={1} style={[bodyText(k, 15), { flex: 1, fontWeight: '600' }]}>{label}</Text>
      {size && <Text maxFontSizeMultiplier={1} style={bodyText(k, 13, Colors.textSecondary)}>{size}</Text>}
    </View>
  );
  const file = (id: Target, name: string, inside: ReactNode) => (
    <Spot id={id} label={name} round={10 * k} style={want === id && { borderRadius: 10 * k, backgroundColor: Colors.surfaceRaised }}>
      {inside}
    </Spot>
  );
  const title = view.over === 'picker' ? t('guide.folder') : view.over === 'sheet' ? t('guide.game') : t('updates.otaTitle');
  return (
    <View style={[StyleSheet.absoluteFill, { justifyContent: wide ? 'center' : 'flex-end', alignItems: 'center', zIndex: 3 }]}>
      <Animated.View style={[StyleSheet.absoluteFill, { backgroundColor: '#0A0619B8', opacity: v }]} />
      <Animated.View
        style={{
          width: wide ? 430 * k : '100%', padding: 10 * k, backgroundColor: Colors.surface, borderWidth: 2, borderColor: Colors.border,
          borderTopLeftRadius: 18 * k, borderTopRightRadius: 18 * k, borderBottomLeftRadius: wide ? 18 * k : 0, borderBottomRightRadius: wide ? 18 * k : 0,
          transform: [{ translateY: frames(v, [[0, h * 0.5, ease.inOut], [1, 0]]) }],
        }}>
        <Text maxFontSizeMultiplier={1} style={{ fontFamily: Fonts.story, fontSize: 23 * k, color: Colors.text, marginHorizontal: 8 * k, marginBottom: 5 * k }}>{title}</Text>
        {view.over === 'picker' && (
          <>
            {row(t('guide.photo'), 'photo', t('guide.patchSize').replace('14', '3'))}
            {file('f-game', t('guide.gameFile'), row(t('guide.gameFile'), 'game', t('guide.gameSize')))}
            {file('f-patch', t('guide.patchFile'), row(t('guide.patchFile'), 'patch', t('guide.patchSize')))}
          </>
        )}
        {view.over === 'sheet' && (
          <>
            {['rename', 'exportSaves', 'importSaves', 'copies', 'applyPatch'].map((x) => row(t(`library.${x}`)))}
            {file('report', t('library.report'), row(t('library.report')))}
          </>
        )}
        {view.over === 'update' && (
          <>
            <Text maxFontSizeMultiplier={1} style={[bodyText(k, 14.5, Colors.textSecondary), { marginHorizontal: 8 * k, marginBottom: 10 * k }]}>{t('updates.otaBody')}</Text>
            <View style={{ flexDirection: 'row', gap: 12 * k, paddingHorizontal: 6 * k, paddingBottom: 4 * k }}>
              <View style={{ flex: 1 }}><GuideButton second label={t('updates.later')} size={14} height={46} /></View>
              <Spot id="restart" label={t('updates.restartNow')} round={14 * k} style={{ flex: 1 }}>
                <GuideButton label={t('updates.restartNow')} size={14} height={46} />
              </Spot>
            </View>
          </>
        )}
      </Animated.View>
    </View>
  );
}
