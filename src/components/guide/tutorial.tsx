import { useCallback, useEffect, useRef, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Animated, Platform, Pressable, StyleSheet, Text, View, type LayoutChangeEvent } from 'react-native';

import { Desk } from './desk';
import { Devices } from './devices';
import { Dialog, NextButton, YourTurn } from './dialog';
import { Download } from './download';
import { GuideButton, RoomProvider, useRoom, type Room } from './kit';
import { cartridgeAt, Lab } from './lab';
import { curve, ease, frames, NATIVE, useTo } from './motion';
import { PretendApp } from './pretend-app';
import { Quiz } from './quiz';
import { Sky } from './sky';
import { CHAPTERS, SPOKEN, STEPS, type Step } from './steps';
import { Colors, Fonts } from '@/constants/theme';

type How = 'rise' | 'slide' | 'dive' | 'cut';
type Layer = { id: number; step: Step; dir: number; turn: number; enter: { how: How; v: Animated.Value }; leave?: { how: How; dir: number; v: Animated.Value } };

const LENGTH: Record<How, number> = { rise: 800, slide: 480, dive: 950, cut: 0 };
/** Things with their own names in the texts: the buttons as the app calls them. */
export function useWords() {
  const { t } = useTranslation();
  const words = {
    add: t('tabs.add'), choose: t('add.choose'), import: t('add.import'), play: t('library.play'), report: t('library.report'),
    restart: t('updates.restartNow'), settings: t('tabs.settings'), help: t('settings.help'), gameFile: t('guide.gameFile'), patchFile: t('guide.patchFile'),
  };
  return (key: string) => t(`guide.${key}`, words);
}

type Props = {
  from: number;
  room: Omit<Room, 'h'>;
  /** The whole window, for what is behind. */
  height: number;
  skip: (at: number) => void;
  /** The last question: has the file, or not yet. */
  end: (ready: boolean) => void;
  still: boolean;
  backRef: React.RefObject<(() => boolean) | null>;
};

export function Tutorial({ from, room: outer, height, still, skip, end, backRef }: Props) {
  const { t } = useTranslation();
  const say = useWords();
  const { k, w } = outer;
  const [stageH, setStageH] = useState(0);
  const [layers, setLayers] = useState<Layer[]>(() => [first(STEPS[from], still)]);
  const [i, setI] = useState(from);
  const [turn, setTurn] = useState(1);
  /** The answer to a challenge, instead of the text of the step. */
  const [reply, setReply] = useState<{ text: string; won: boolean; n: number } | null>(null);
  const [whole, setWhole] = useState(false);
  const written = useRef(false);
  const [shake] = useState(() => new Animated.Value(0));
  const step = STEPS[i];
  const room: Room = { ...outer, h: stageH };
  const waits = step.stage === 'app' || (step.stage === 'quiz' && !reply?.won);
  const ending = step.stage === 'lab' && !!step.end;

  const go = useCallback(
    (to: number, dir: 1 | -1) => {
      const next = STEPS[to];
      if (!next) return;
      const id = turn + 1;
      written.current = false;
      setTurn(id);
      setI(to);
      setReply(null);
      setWhole(false);
      setLayers((all) => {
        const top = all[all.length - 1];
        // The same scene goes on; a new challenge has its own cards.
        if (top.step.stage === next.stage && next.stage !== 'quiz') return [{ ...top, step: next, dir, turn: id }];
        const dive = (dir > 0 && top.step.stage === 'lab' && next.stage === 'app') || (dir < 0 && top.step.stage === 'app' && next.stage === 'lab' && next.item === 'later');
        const into = top.step.stage === 'lab' && top.step.item === 'later';
        const how: How = still ? 'cut' : dive && (dir < 0 || into) ? 'dive' : 'slide';
        const v = new Animated.Value(0);
        return [{ ...top, leave: { how, dir, v } }, { id, step: next, dir, turn: id, enter: { how, v } }];
      });
    },
    [turn, still],
  );

  // One movement for the scene that leaves and the one that arrives.
  const moving = layers[layers.length - 1].enter;
  useEffect(() => {
    const move = Animated.timing(moving.v, { toValue: 1, duration: LENGTH[moving.how], easing: ease.linear, useNativeDriver: NATIVE });
    move.start(({ finished }) => {
      if (finished) setLayers((all) => (all.length > 1 ? all.slice(-1) : all));
    });
    return () => move.stop();
  }, [moving]);

  const next = () => {
    if (waits || ending) return;
    go(i + 1, 1);
  };
  /** A tap anywhere on a scene that asks for nothing does what Next does, so none is ever lost. */
  const tapped = () => {
    if (step.stage === 'app') {
      shake.setValue(0);
      Animated.timing(shake, { toValue: 1, duration: still ? 0 : 400, easing: ease.linear, useNativeDriver: NATIVE }).start();
    } else if (!written.current) setWhole(true);
    else next();
  };

  const keys = useRef<(e: KeyboardEvent) => void>(undefined);
  useEffect(() => {
    backRef.current = () => {
      if (!i) return false;
      go(i - 1, -1);
      return true;
    };
    keys.current = (e) => {
      if (e.ctrlKey || e.metaKey || e.altKey) return;
      const onButton = (e.target as HTMLElement | null)?.closest?.('[role=button],button');
      if (e.key === 'ArrowLeft' && i) go(i - 1, -1);
      else if (e.key === 'ArrowRight') next();
      else if ((e.key === 'Enter' || e.key === ' ') && !onButton && !waits && !ending) {
        e.preventDefault();
        tapped();
      }
    };
  });
  useEffect(() => {
    if (Platform.OS !== 'web') return;
    const press = (e: KeyboardEvent) => keys.current?.(e);
    window.addEventListener('keydown', press);
    return () => window.removeEventListener('keydown', press);
  }, []);

  const dark = step.stage !== 'lab' && step.stage !== 'desk';
  const text = say(reply?.text ?? step.text);
  return (
    <RoomProvider value={room}>
      <Sky dark={dark} w={w} h={height} />
      <Top chapter={step.chapter} i={i} skip={() => skip(i)} k={k} />
      <View style={styles.stage} onLayout={(e: LayoutChangeEvent) => setStageH(Math.round(e.nativeEvent.layout.height))}>
        {stageH > 0 && layers.map((layer) => (
          <Moving key={layer.id} layer={layer}>
            <Pressable accessible={false} focusable={false} tabIndex={-1} onPress={tapped} style={styles.fill}>
              <Scene
                layer={layer}
                go={() => go(i + 1, 1)}
                answer={(text, won) => {
                  written.current = false;
                  setWhole(false);
                  setReply((r) => ({ text, won, n: (r?.n ?? 0) + 1 }));
                }}
              />
            </Pressable>
          </Moving>
        ))}
      </View>
      <Dialog
        who={step.who} name={t(`guide.${step.who}`)} face={dark} text={text} turn={`${turn}.${reply?.n ?? 0}`} whole={whole}
        written={() => { written.current = true; }} all={SPOKEN.map(say)} shake={shake}>
        {ending ? (
          <>
            <View style={{ flex: 1.25 }}><GuideButton label={t('guide.yesHere')} size={13.5} onPress={() => end(true)} /></View>
            <View style={{ flex: 1 }}><GuideButton second label={t('guide.notYet')} size={13.5} onPress={() => end(false)} /></View>
          </>
        ) : (
          <>
            <GuideButton second disabled={!i} label={waits ? '◀' : `◀ ${t('guide.back')}`} spoken={t('guide.back')} onPress={() => go(i - 1, -1)} />
            {waits ? <YourTurn label={t(step.stage === 'quiz' ? 'guide.choose' : 'guide.yourTurn')} /> : <NextButton label={t('guide.next')} onPress={next} />}
            {step.stage === 'app' && (
              <GuideButton label={t('guide.doIt')} size={13} onPress={() => go(i + 1, 1)} style={styles.doIt} textStyle={styles.doItText} />
            )}
          </>
        )}
      </Dialog>
    </RoomProvider>
  );
}

const first = (step: Step, still: boolean): Layer => ({ id: 1, step, dir: 1, turn: 1, enter: { how: still ? 'cut' : 'rise', v: new Animated.Value(0) } });

function Scene({ layer, go, answer }: { layer: Layer; go: () => void; answer: (text: string, won: boolean) => void }) {
  const { step, dir, turn, enter } = layer;
  if (step.stage === 'lab') return <Lab step={step} dir={dir} turn={turn} />;
  if (step.stage === 'desk') return <Desk />;
  if (step.stage === 'download') return <Download />;
  if (step.stage === 'devices') return <Devices />;
  if (step.stage === 'quiz') return <Quiz options={step.options} answer={(o) => answer(o.no ?? step.ok, !o.no)} />;
  return <PretendApp step={step} turn={turn} wait={turn === layer.id && enter.how === 'dive' ? 1000 : 620} go={go} />;
}

/** How a scene comes in and goes away. */
function Moving({ layer, children }: { layer: Layer; children: React.ReactNode }) {
  const room = useRoom();
  const { w } = room;
  const { enter, leave } = layer;
  const { how, v } = leave ?? enter;
  const dir = leave?.dir ?? layer.dir;
  let style: object = {};
  if (how === 'rise') style = { opacity: v, transform: [{ translateY: frames(v, [[0, 30], [1, 0]]) }] };
  else if (how === 'slide') style = { transform: [{ translateX: leave ? frames(v, [[0, 0, ease.inOut], [1, -dir * w]]) : frames(v, [[0, dir * w, ease.inOut], [1, 0]]) }] };
  else if (how === 'dive') style = dive(room, v, layer.step.stage === 'app', leave ? leave.dir > 0 : layer.dir > 0);
  return (
    <Animated.View pointerEvents={leave ? 'none' : 'auto'} style={[StyleSheet.absoluteFill, { zIndex: how === 'dive' && layer.step.stage === 'app' ? 1 : 0 }, style]}>
      {children}
    </Animated.View>
  );
}

/** Into the little screen of the cartridge, where the app already is, or back out of it: one camera moves both scenes. */
function dive(room: Room, v: Animated.Value, app: boolean, inwards: boolean) {
  const { w, h } = room;
  const c = cartridgeAt(room);
  const zoom = Math.max(w / (c.w * 0.75), h / (c.h * 0.58));
  // The point that stays where it is while everything grows around it.
  const fix = (at: number, middle: number) => (zoom * at - middle) / (zoom - 1) - middle;
  const [x, y] = [fix(c.x, w / 2), fix(c.y, h / 2)];
  const slow = (p: number) => (p < 0.5 ? 4 * p ** 3 : 1 - (2 - 2 * p) ** 3 / 2);
  const time = (p: number) => slow(inwards ? p : 1 - p);
  const part = (a: number, b: number, p: number) => Math.min(1, Math.max(0, (p - a) / (b - a)));
  const scale = (p: number) => zoom ** (time(p) - (app ? 1 : 0));
  return {
    opacity: curve(v, (p) => (app ? part(0.05, 0.4, time(p)) : 1 - part(0.6, 0.95, time(p)))),
    transform: [{ translateX: curve(v, (p) => x * (1 - scale(p))) }, { translateY: curve(v, (p) => y * (1 - scale(p))) }, { scale: curve(v, scale) }],
  };
}

function Top({ chapter, i, skip, k }: { chapter: number; i: number; skip: () => void; k: number }) {
  const { t } = useTranslation();
  const { wide } = useRoom();
  const begin = STEPS.findIndex((s) => s.chapter === chapter);
  const length = STEPS.filter((s) => s.chapter === chapter).length;
  return (
    <View style={{ flexDirection: 'row', alignItems: 'center', gap: 12 * k, paddingHorizontal: (wide ? 24 : 16) * k, paddingTop: 12 * k, paddingBottom: 8 * k, zIndex: 5 }}>
      <View style={{ flex: 1 }}>
        <View style={{ flexDirection: 'row', gap: 3 * k }}>
          {CHAPTERS.map((c, n) => (
            <Bar key={c} full={n < chapter ? 1 : n > chapter ? 0 : (i - begin + 1) / length} h={7 * k} />
          ))}
        </View>
        <Text maxFontSizeMultiplier={1.15} numberOfLines={1} accessibilityRole="header" style={{ marginTop: 6 * k, fontFamily: Fonts.labelBold, fontSize: 13 * k, color: Colors.text }}>
          {`${chapter + 1}. ${t(`guide.${CHAPTERS[chapter]}`)}`}
        </Text>
      </View>
      <Pressable accessibilityRole="button" onPress={skip} hitSlop={8} style={({ pressed }) => ({ minHeight: 44, justifyContent: 'center', paddingHorizontal: 14 * k, borderRadius: 10 * k, backgroundColor: '#160B3A8C', opacity: pressed ? 0.6 : 1 })}>
        <Text maxFontSizeMultiplier={1.15} style={{ color: Colors.text, fontWeight: '600', fontSize: 15 * k }}>{t('guide.skip')}</Text>
      </Pressable>
    </View>
  );
}

function Bar({ full, h }: { full: number; h: number }) {
  const { still } = useRoom();
  const [w, setW] = useState(0);
  const v = useTo(full, { duration: 500, easing: ease.css, still });
  return (
    <View onLayout={(e) => setW(e.nativeEvent.layout.width)} style={{ flex: 1, height: h, backgroundColor: '#FFFFFF2B', overflow: 'hidden' }}>
      <Animated.View style={{ width: '100%', height: '100%', backgroundColor: Colors.accent, transform: [{ translateX: v.interpolate({ inputRange: [0, 1], outputRange: [-w - 2, 0] }) }] }} />
    </View>
  );
}

const styles = StyleSheet.create({
  stage: { flex: 1, zIndex: 1 },
  fill: { flex: 1 },
  doIt: { backgroundColor: '#DED5FF', borderColor: '#B9AEE8' },
  doItText: { color: '#3A2390' },
});
