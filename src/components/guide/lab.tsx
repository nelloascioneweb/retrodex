import { useEffect, useRef, useState, type ReactNode } from 'react';
import { useTranslation } from 'react-i18next';
import { Animated, StyleSheet, Text, View } from 'react-native';

import { isMac } from '../../../modules/retrodex-engine';
import { Bump, DETAILS, Drops, Dust, Entrance, Races } from './entrance';
import { Blinking, Bob, FilePic, Paper, Pic, Shadow, shapeOf, Tag, useRoom, type PictureName, type Room } from './kit';
import { curve, ease, frames, NATIVE, scatter, turns, useLoop, useOnce, useTo } from './motion';
import type { ItemMode, ItemName, Step, Who } from './steps';
import { Colors, Fonts } from '@/constants/theme';

type LabStep = Extract<Step, { stage: 'lab' }>;
/** `null`: it has just come out, its details follow in a moment. */
type Mode = ItemMode | null;
type Shown = { item: ItemName; mode: Mode; comes: boolean };

const GROUND = 0.09;
const PAIRS: ItemName[] = ['rom', 'patch'];

function itemHeight({ w, h, wide }: Room, item: ItemName): number {
  if (item === 'deez') return actorHeight({ w, h, wide });
  if (wide) return Math.min(w * 0.4, h * (item === 'dragon' ? 0.52 : item === 'later' ? 0.38 : 0.46));
  if (item === 'dragon') return Math.min(h * 0.34, w * 0.52);
  if (item === 'later') return Math.min(h * 0.25, w * 0.4);
  if (PAIRS.includes(item)) return Math.min(h * 0.27, w * 0.36);
  return Math.min(h * 0.32, w * 0.44);
}
const PICTURE: Partial<Record<ItemName, PictureName>> = { deez: 'deez', dragon: 'dragon', console: 'console', fix: 'console', later: 'cart' };
function boxOf(room: Room, item: ItemName) {
  const h = itemHeight(room, item);
  return { h, w: h * shapeOf(PICTURE[item] ?? 'game') };
}
const actorHeight = ({ w, h, wide }: Pick<Room, 'w' | 'h' | 'wide'>) => (wide ? Math.min(h * 0.82, w * 0.7) : Math.min(h * 0.62, w * 1.12));
const spotAt = ({ w, wide }: Room) => w * (wide ? 0.65 : 0.7);

/** Where the little screen of the cartridge is: the camera goes in there. */
export function cartridgeAt(room: Room) {
  const h = itemHeight(room, 'later');
  return { x: spotAt(room), y: room.h * (1 - GROUND) - h / 2, w: h * shapeOf('cart'), h };
}

const later = (ms: number) => new Promise((r) => setTimeout(r, ms));

/** Who explains, and what comes out of the cartridge. */
export function Lab({ step, dir, turn }: { step: LabStep; dir: number; turn: number }) {
  const room = useRoom();
  const { w, h, wide, still, k } = room;
  const [who, setWho] = useState<Who>(step.who);
  const [shown, setShown] = useState<Shown | null>(null);
  const [gone, setGone] = useState<(Shown & { id: number }) | null>(null);
  const [thrown, setThrown] = useState(0);
  const [burst, setBurst] = useState<{ id: number; n: number; far: number } | null>(null);
  const [away] = useState(() => new Animated.Value(0));
  const [hop] = useState(() => new Animated.Value(0));
  const now = useRef({ who, shown });
  const landed = useRef<() => void>(undefined);

  useEffect(() => {
    let live = true;
    const show = (s: Shown | null) => {
      now.current.shown = s;
      setShown(s);
    };
    const move = (toValue: number, duration: number, easing: (t: number) => number) =>
      new Promise<void>((r) => Animated.timing(away, { toValue, duration, easing, useNativeDriver: NATIVE }).start(() => r()));
    void (async () => {
      const mode = step.mode ?? '';
      const before = now.current.shown;
      const same = before?.item === step.item;
      if (same) show({ ...before, mode });
      else if (before) {
        setGone({ ...before, id: turn });
        show(null);
      }
      // One leaves on the left, the other comes in from there.
      if (now.current.who !== step.who) {
        if (!still) await move(1, 380, ease.fall);
        if (!live) return;
        now.current.who = step.who;
        setWho(step.who);
        if (still) away.setValue(0);
        else void move(0, 520, ease.inOut);
      } else void move(0, still ? 0 : 200, ease.inOut);
      if (!same) {
        const comes = dir > 0 && !still;
        // Only the dragon comes out of the cartridge.
        if (comes && step.item === 'dragon') {
          await later(260);
          if (!live) return;
          hop.setValue(0);
          Animated.timing(hop, { toValue: 1, duration: 450, easing: ease.linear, useNativeDriver: NATIVE }).start();
          await new Promise<void>((r) => {
            landed.current = r;
            setThrown(turn);
          });
          if (!live) return;
          setThrown(0);
          setBurst({ id: turn, n: 16, far: 150 });
        }
        if (comes) {
          show({ item: step.item, mode: null, comes });
          await later(DETAILS[step.item]);
          if (!live) return;
        }
        show({ item: step.item, mode, comes });
      }
      if (step.party && !still) {
        await later(step.item === 'deez' ? 1150 : 500);
        if (live) setBurst({ id: turn + 0.5, n: 26, far: 230 });
      }
    })();
    return () => {
      live = false;
      setThrown(0);
    };
    // Each turn is a new scene, also when the same step comes back.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [turn]);

  const paired = step.mode === 'pair';
  const pair = useTo(paired ? 1 : 0, { duration: 650, easing: ease.inOut, still });
  const ah = actorHeight(room);
  const aw = ah * shapeOf('host');
  const small = wide ? 1 : Math.min(h * 0.54, w * 0.84) / ah;
  const to = (a: number, b: number) => pair.interpolate({ inputRange: [0, 1], outputRange: [a, b] });
  const ground = h * GROUND;
  const spot = spotAt(room);
  const cart = (wide ? 84 : 58) * k;
  return (
    <View style={StyleSheet.absoluteFill} pointerEvents="none">
      <Animated.View
        style={{
          position: 'absolute',
          left: w * (wide ? 0.32 : 0.26) - aw / 2,
          bottom: ground,
          width: aw,
          height: ah,
          transform: [
            { translateX: Animated.add(to(0, w * (wide ? -0.06 : -0.09)), away.interpolate({ inputRange: [0, 1], outputRange: [0, -w * 0.75] })) },
            { translateY: Animated.add(to(0, (ah * (1 - small)) / 2), frames(hop, [[0, 0], [0.4, -ah * 0.07], [1, 0]])) },
            { scale: to(1, small) },
          ],
        }}>
        <Shadow w={aw} h={ah} />
        <Bob h={ah}>
          <Blinking key={who} name={who} h={ah} />
        </Bob>
      </Animated.View>

      <View style={{ position: 'absolute', left: spot, bottom: ground, width: 0, height: 0 }}>
        {gone && (
          <Away key={gone.id} done={() => setGone(null)}>
            <Item {...gone} />
          </Away>
        )}
        {!!thrown && <Thrown key={thrown} size={cart} dx={-w * (wide ? 0.27 : 0.34)} up={h * 0.3} done={() => landed.current?.()} />}
        {shown && (
          shown.comes ? (
            <Entrance key={shown.item} item={shown.item} box={boxOf(room, shown.item)}>
              <Item {...shown} />
            </Entrance>
          ) : (
            <Standing key={shown.item}>
              <Item {...shown} />
            </Standing>
          )
        )}
        {burst && <Burst key={burst.id} {...burst} flash={burst.n === 16} />}
      </View>
    </View>
  );
}

/** Its children stand with their feet on this point. */
const Standing = ({ children, style }: { children: ReactNode; style?: object }) => (
  <Animated.View style={[{ position: 'absolute', bottom: 0, left: -400, width: 800, alignItems: 'center' }, style]}>{children}</Animated.View>
);

function Away({ children, done }: { children: ReactNode; done: () => void }) {
  const v = useOnce(220, done);
  return <Standing style={{ transform: [{ scale: frames(v, [[0, 1], [1, 0.01]]) }] }}>{children}</Standing>;
}

/** The cartridge flies, lands and shakes. */
function Thrown({ size, dx, up, done }: { size: number; dx: number; up: number; done: () => void }) {
  const v = useOnce(1140, done);
  const FLY = 0.63;
  const part = (x: number) => Math.min(1, x / FLY);
  const rest = -size / 2;
  return (
    <Animated.View
      style={{
        position: 'absolute',
        left: -size / 2,
        top: -size / 2,
        transform: [
          { translateX: curve(v, (x) => dx * (1 - part(x))) },
          { translateY: curve(v, (x) => -up * (1 - part(x)) - Math.sin(part(x) * Math.PI) * up * 1.25 + rest * part(x)) },
          { rotate: turns(v, [[0, 0, ease.linear], [FLY, 720], [0.7, 706], [0.78, 734], [0.86, 706], [0.93, 734], [1, 720]]) },
        ],
      }}>
      <Pic name="cart" w={size} />
    </Animated.View>
  );
}

const COLOURS = [Colors.accent, '#FFFFFF', '#FFE08A', '#C4B6FF'];

function Burst({ n, far, flash }: { n: number; far: number; flash: boolean }) {
  const { k, w, h } = useRoom();
  const v = useOnce(950);
  const size = Math.min(w, h) * 0.5;
  return (
    <>
      {flash && (
        <Animated.View
          style={{
            position: 'absolute',
            left: -size / 2,
            bottom: -size * 0.2,
            width: size,
            height: size,
            borderRadius: size,
            borderWidth: size * 0.12,
            borderColor: '#7CFFC4AA',
            backgroundColor: '#FFFFFF',
            opacity: frames(v, [[0, 0], [0.22, 1], [0.65, 0], [1, 0]]),
            transform: [{ scale: frames(v, [[0, 0.1], [0.22, 1.1], [0.65, 1.7], [1, 1.7]]) }],
          }}
        />
      )}
      {Array.from({ length: n }, (_, i) => {
        const a = (i / n) * Math.PI * 2;
        const d = far * k * (0.55 + scatter(i + 1) * 0.5);
        const end = 0.72 + scatter(i + 31) * 0.28;
        return (
          <Animated.View
            key={i}
            style={{
              position: 'absolute',
              width: 8 * k,
              height: 8 * k,
              backgroundColor: COLOURS[i % 4],
              transform: [
                { translateX: frames(v, [[0, 0], [end, Math.cos(a) * d], [1, Math.cos(a) * d]]) },
                { translateY: frames(v, [[0, -60 * k], [end, Math.sin(a) * d - 60 * k], [1, Math.sin(a) * d - 60 * k]]) },
                { scale: frames(v, [[0, 1.4], [end, 0], [1, 0]]) },
              ],
            }}
          />
        );
      })}
    </>
  );
}

/** Grows into its place when `on`. */
function Grow({ on, delay = 0, style, children }: { on: boolean; delay?: number; style?: object; children: ReactNode }) {
  const { still } = useRoom();
  const v = useTo(on ? 1 : 0, { delay, still, from: 0 });
  return <Animated.View style={[{ position: 'absolute', opacity: v.interpolate({ inputRange: [0, 0.2], outputRange: [0, 1], extrapolate: 'clamp' }), transform: [{ scale: v }] }, style]}>{children}</Animated.View>;
}

/** A plate over an item, as wide as it needs, centred on `x`. */
const Over = ({ x, bottom, ...rest }: { x: number; bottom: number; on: boolean; delay?: number; children: ReactNode }) => (
  <Grow {...rest} style={{ left: x - 200, width: 400, bottom, alignItems: 'center' }} />
);

function Item({ item, mode, comes }: Shown) {
  const { t } = useTranslation();
  const room = useRoom();
  const h = itemHeight(room, item);
  if (item === 'deez' || item === 'dragon') return <Body w={h * shapeOf(item)} h={h} main={<Blinking name={item} h={h} />} />;
  if (item === 'keys') return <Keys comes={comes} />;
  if (item === 'win') {
    const w = h * shapeOf('game');
    return (
      <Body w={w} h={h} main={<FilePic kind="game" label="WINDOWS" h={h} />}>
        <View style={{ position: 'absolute', left: w / 2 - 200, width: 400, bottom: h * 1.05, flexDirection: 'row', justifyContent: 'center', gap: 4 * room.k }}>
          {['.zip', '.rar', '.7z'].map((x, i) => (
            <Late key={x} on={mode !== null} delay={i * 120}>
              <Tag>{x}</Tag>
            </Late>
          ))}
        </View>
        <Grow on={mode !== null} delay={450} style={{ left: w / 2 - 200, width: 400, bottom: -h * 0.04, alignItems: 'center' }}>
          <Tag bad>{t('guide.tagZip')}</Tag>
        </Grow>
      </Body>
    );
  }
  if (item === 'rom' || item === 'patch') return <Pair item={item} h={h} on={mode === 'pair'} comes={comes} />;
  if (item === 'fix') return <Fix h={h} mode={mode} />;
  if (item === 'console') return <Console h={h} on={mode !== null || !comes} />;
  return <Later h={h} on={mode !== null} />;
}

function Late({ on, delay, children }: { on: boolean; delay: number; children: ReactNode }) {
  const { still } = useRoom();
  const v = useTo(on ? 1 : 0, { delay, still, from: 0 });
  return (
    <Animated.View style={{ opacity: v.interpolate({ inputRange: [0, 0.5], outputRange: [0, 1], extrapolate: 'clamp' }), transform: [{ translateY: v.interpolate({ inputRange: [0, 1], outputRange: [30, 0] }) }, { scale: v.interpolate({ inputRange: [0, 1], outputRange: [0.4, 1] }) }] }}>
      {children}
    </Animated.View>
  );
}

function Body({ w, h, main, shadow, children }: { w: number; h: number; main: ReactNode; shadow?: ReactNode; children?: ReactNode }) {
  return (
    <View style={{ width: w, height: h }}>
      {shadow ?? <Shadow w={w} h={h} />}
      <Bob h={h}>{main}</Bob>
      {children}
    </View>
  );
}

/** An empty console with its question mark: then a cartridge goes in and the dragon lights up. */
function Console({ h, on }: { h: number; on: boolean }) {
  const { still } = useRoom();
  const w = h * shapeOf('console');
  const blink = useLoop(1600, still);
  return (
    <Body
      w={w}
      h={h}
      main={
        <View>
          <Pic name="console" h={h} />
          <View style={[styles.screen, { left: w * 0.16, right: w * 0.16, top: h * 0.205, height: h * 0.35 }]}>
            {on && (
              <Animated.Text maxFontSizeMultiplier={1} style={{ fontFamily: Fonts.title, fontSize: h * 0.24, lineHeight: h * 0.3, color: Colors.accent, opacity: frames(blink, [[0, 1], [0.5, 0.15], [1, 1]]) }}>
                ?
              </Animated.Text>
            )}
          </View>
        </View>
      }
    />
  );
}

/** The game that breaks down, then plays. */
function Fix({ h, mode }: { h: number; mode: Mode }) {
  const { t } = useTranslation();
  const { still } = useRoom();
  const w = h * shapeOf('console');
  const v = useLoop(1600, still);
  const bug = mode === 'bug';
  const shake = turns(v, [[0, 0], [0.6, 0], [0.7, -7], [0.77, 7], [0.85, -7], [0.92, 7], [1, 0]]);
  const jump = frames(v, [[0, 0, ease.linear], [0.15, 0], [0.16, h * 0.02], [0.45, h * 0.02], [0.46, 0], [0.75, 0], [0.76, h * 0.02], [1, h * 0.02]]);
  const good = useTo(mode === 'fixed' ? 1 : 0, { delay: 250, still });
  return (
    <Body
      w={w}
      h={h}
      main={
        <Animated.View style={bug && { transform: [{ rotate: shake }] }}>
          <Pic name="console" h={h} />
          <View style={[styles.screen, { left: w * 0.16, right: w * 0.16, top: h * 0.205, height: h * 0.35 }]}>
            {bug && (
              <Animated.View style={{ transform: [{ translateX: jump }] }}>
                <Pic name="glitch" h={h * 0.29} />
              </Animated.View>
            )}
            <Animated.View style={{ position: 'absolute', opacity: good }}>
              <Pic name="dragon" h={h * 0.29} />
            </Animated.View>
          </View>
        </Animated.View>
      }>
      <Over x={w / 2} bottom={h * 1.08} on={bug}>
        <Tag bad>{t('guide.tagError')}</Tag>
      </Over>
      <Over x={w / 2} bottom={h * 1.08} on={mode === 'fixed'} delay={300}>
        <Tag>{t('guide.tagFixed')}</Tag>
      </Over>
    </Body>
  );
}

/** Two files side by side: GBA and DS, or a game and the patch made for that version of it. */
function Pair({ item, h, on, comes }: { item: 'rom' | 'patch'; h: number; on: boolean; comes: boolean }) {
  const { t } = useTranslation();
  const { w: room, k, still } = useRoom();
  const patch = item === 'patch';
  const w = h * shapeOf('game');
  const aside = useTo(on ? 1 : 0, { duration: 600, easing: ease.inOut, still, from: patch ? 0 : 1 });
  const races = comes && !patch;
  // The two games run in by themselves.
  const mate = useTo(on ? 1 : 0, { duration: 600, still, from: patch ? 0 : 1 });
  const version = (delay: number) => (
    <Grow on={on} delay={delay} style={{ left: w * 0.09, right: w * 0.09, bottom: h * 0.07, height: h * 0.19, backgroundColor: Colors.accent, alignItems: 'center', justifyContent: 'center' }}>
      <Text maxFontSizeMultiplier={1} style={{ fontFamily: Fonts.labelBold, fontSize: h * 0.12, color: Colors.silhouette, includeFontPadding: false }}>v2.0</Text>
    </Grow>
  );
  const ending = (x: string) => (
    <Over x={w / 2} bottom={h * 1.05} on={on} delay={comes ? 900 : 200}>
      <Tag>{x}</Tag>
    </Over>
  );
  return (
    <Animated.View style={{ transform: [{ translateX: aside.interpolate({ inputRange: [0, 1], outputRange: [0, room * 0.09] }) }] }}>
      <Animated.View
        style={{
          position: 'absolute',
          left: -w * 1.04,
          opacity: mate.interpolate({ inputRange: [0, 0.6], outputRange: [0, 1], extrapolate: 'clamp' }),
          transform: [
            { translateX: mate.interpolate({ inputRange: [0, 1], outputRange: [-w * 0.6, 0] }) },
            { scale: mate.interpolate({ inputRange: [0, 1], outputRange: [0.3, 1] }) },
          ],
        }}>
        <Races on={races} from={-1} box={{ w, h }}>
          <FilePic kind={patch ? 'game' : 'gba'} label={patch ? t('guide.tagGame') : 'GBA'} h={h} />
        </Races>
        {patch ? version(600) : ending('.gba')}
      </Animated.View>
      <Body
        w={w}
        h={h}
        shadow={
          <Races on={races} from={1} box={{ w, h }}>
            <View style={{ width: w, height: h, marginBottom: -h }}>
              <Shadow w={w} h={h} />
            </View>
          </Races>
        }
        main={
          <Races on={races} from={1} box={{ w, h }}>
            <FilePic kind={patch ? 'patch' : 'ds'} label={patch ? t('guide.tagPatch') : 'DS'} h={h} />
            {patch && version(1000)}
          </Races>
        }>
        {!patch && ending('.nds')}
      </Body>
      {races && (
        <View style={{ position: 'absolute', left: -w * 0.02, top: h, width: 0, height: 0 }}>
          <View style={{ position: 'absolute', left: -w * 0.48, top: -h * 0.52 - w * 0.48 }}>
            <Bump size={w * 0.96} after={480} />
          </View>
          <Dust after={820} big={0.8} />
        </View>
      )}
      {patch && (
        <>
          <Grow on={on} delay={1100} style={{ left: -w * 0.02 - w * 0.17, top: h * 0.3 - w * 0.17 }}>
            <View style={{ width: w * 0.34, height: w * 0.34, borderRadius: w, borderWidth: 3 * k, borderColor: Colors.silhouette, backgroundColor: Colors.accent, alignItems: 'center', justifyContent: 'center' }}>
              <Pic name="check" h={w * 0.2} />
            </View>
          </Grow>
          <Over x={-w * 0.02} bottom={h * 1.06} on={on} delay={1300}>
            <Tag>{t('guide.tagFits')}</Tag>
          </Over>
        </>
      )}
    </Animated.View>
  );
}

/** A patch and a save go into the cartridge, one after the other. */
function Later({ h, on }: { h: number; on: boolean }) {
  const { t } = useTranslation();
  const { still } = useRoom();
  const w = h * shapeOf('cart');
  const v = useLoop(3600, still, 0.25);
  const into = (tall: number, phase: number) => ({
    opacity: frames(v, [[0, 0], [0.14, 1], [0.62, 1], [0.66, 0], [1, 0]], phase),
    transform: [
      { translateY: frames(v, [[0, -tall * 0.7], [0.14, 0], [0.38, 0, ease.fall], [0.62, tall * 0.95], [1, tall * 1.1]], phase) },
      { scale: frames(v, [[0, 0.6], [0.14, 1], [0.38, 1, ease.fall], [0.62, 0.7], [1, 0.5]], phase) },
    ],
  });
  return (
    <View style={{ width: w, height: h }}>
      <Shadow w={w} h={h} />
      {on && (
        <>
          <Animated.View style={[{ position: 'absolute', bottom: h * 0.92, left: -w * 0.12 }, into(h * 0.86, 0)]}>
            <FilePic kind="patch" label={t('guide.tagPatch')} h={h * 0.86} />
          </Animated.View>
          <Animated.View style={[{ position: 'absolute', bottom: h * 0.92, right: -w * 0.12 }, into(h * 0.66, still ? 0 : 0.5)]}>
            <Pic name="save" h={h * 0.66} />
          </Animated.View>
        </>
      )}
      <Bob h={h}>
        <Pic name="cart" h={h} />
      </Bob>
    </View>
  );
}

/** The keys of the computer that a player needs to know. */
function Keys({ comes }: { comes: boolean }) {
  const { k: usual, w, still } = useRoom();
  const k = Math.min(usual, w / 620);
  const v = useLoop(1800, still);
  return (
    <View style={{ flexDirection: 'row', gap: 14 * k, marginBottom: 10 * k }}>
      {(isMac() ? ['Fn', 'F1'] : ['F1', 'F11']).map((x, i) => (
        <Drops key={x} on={comes} order={i} box={{ w: 90 * k, h: 110 * k }}>
        <Animated.View
          style={{
            backgroundColor: Paper.paper,
            borderWidth: 5 * k,
            borderBottomWidth: 14 * k,
            borderColor: Colors.silhouette,
            borderRadius: 14 * k,
            paddingHorizontal: 22 * k,
            paddingVertical: 24 * k,
            transform: [{ translateY: frames(v, [[0, 0], [0.12, 8 * k], [0.24, 0], [1, 0]], i * 0.5) }],
          }}>
          <Text maxFontSizeMultiplier={1} style={{ fontFamily: Fonts.labelBold, fontSize: 34 * k, color: Colors.silhouette }}>{x}</Text>
        </Animated.View>
        </Drops>
      ))}
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { position: 'absolute', alignItems: 'center', justifyContent: 'center', overflow: 'hidden' },
});
