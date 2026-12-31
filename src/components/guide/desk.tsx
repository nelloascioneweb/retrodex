import { useTranslation } from 'react-i18next';
import type { ReactNode } from 'react';
import { Animated, StyleSheet, Text, View } from 'react-native';

import { FilePic, Pic, shapeOf, useRoom } from './kit';
import { ease, frames, turns, useLoop, useTo } from './motion';
import { Colors, Fonts } from '@/constants/theme';

/** What Deez writes: his patches are in Italian, whatever the language of the app. */
const LINES = [
  { en: 'Hello!', it: 'Ciao!', from: 0.08, to: 0.17 },
  { en: 'Ready?', it: 'Pronto?', from: 0.2, to: 0.31 },
  { en: "Let's go!", it: 'Andiamo!', from: 0.34, to: 0.46 },
];
const TILT = 7;
const { fall, rise, jump } = ease;

type Rect = { x: number; y: number; w: number; h: number };

/** One frame of the comic. It slams in from a side; what it shows stands straight, in a box a little larger than the frame. */
function Cut({ rect, from, delay, color, children }: { rect: Rect; from: 'left' | 'right' | 'below'; delay: number; color: string; children: (w: number, h: number) => ReactNode }) {
  const { still } = useRoom();
  const v = useTo(1, { duration: 450, delay, easing: rise, still, from: 0 });
  const { x, y, w, h } = rect;
  const away = from === 'below' ? h * 1.2 : (from === 'left' ? -1 : 1) * w * 1.1;
  const slide = v.interpolate({ inputRange: [0, 1], outputRange: [away, 0] });
  const [iw, ih] = [w * 1.08, h * 1.44];
  return (
    <Animated.View style={{ position: 'absolute', left: x, top: y, width: w, height: h, overflow: 'hidden', backgroundColor: color, transform: [from === 'below' ? { translateY: slide } : { translateX: slide }] }}>
      <View style={{ position: 'absolute', left: (w - iw) / 2, top: (h - ih) / 2, width: iw, height: ih, transform: [{ rotate: `${TILT}deg` }] }}>{children(iw, ih)}</View>
    </Animated.View>
  );
}

/** Deez writes a patch at his computer, in three frames cut askew: his face, his hands, the screen. Then the file jumps out of them. */
export function Desk() {
  const { t } = useTranslation();
  const { w, h, wide, still, k } = useRoom();
  const v = useLoop(8400, still, 0.48);
  const white = useTo(1, { duration: 600, delay: 100, easing: rise, still, from: 0 });
  const [W, H] = wide ? [w * 1.12, h * 1.28] : [w * 1.28, h * 1.18];
  const gap = (wide ? 10 : 7) * k;
  let face: Rect, hands: Rect, screen: Rect;
  if (wide) {
    const [a, b] = [(W - gap) * 0.4, ((H - gap) * 1.3) / 2.3];
    face = { x: 0, y: 0, w: a, h: b };
    hands = { x: 0, y: b + gap, w: a, h: H - gap - b };
    screen = { x: a + gap, y: 0, w: W - gap - a, h: H };
  } else {
    const one = (H - 2 * gap) / 3.36;
    face = { x: 0, y: 0, w: W, h: one * 1.2 };
    hands = { x: 0, y: face.h + gap, w: W, h: one * 0.74 };
    screen = { x: 0, y: hands.y + hands.h + gap, w: W, h: one * 1.42 };
  }
  const file = h * (wide ? 0.56 : 0.46);
  const fileW = file * shapeOf('patch');
  return (
    <View style={styles.scene} pointerEvents="none">
      <View style={{ position: 'absolute', left: (w - W) / 2, top: (h - H) / 2, width: W, height: H, transform: [{ rotate: `${-TILT}deg` }] }}>
        <Animated.View style={[StyleSheet.absoluteFill, { backgroundColor: Colors.text, transform: [{ translateX: white.interpolate({ inputRange: [0, 1], outputRange: [-W * 1.1, 0] }) }] }]} />
        <Cut rect={face} from="left" delay={0} color="#4A31BD">{(iw, ih) => <Face w={iw} h={ih} />}</Cut>
        <Cut rect={hands} from="right" delay={180} color="#1A1050">{(iw, ih) => <Hands w={iw} h={ih} />}</Cut>
        <Cut rect={screen} from="below" delay={360} color="#0D1F45">{(iw, ih) => <Screen w={iw} h={ih} v={v} />}</Cut>
      </View>
      <Animated.View
        style={{
          position: 'absolute', left: (w - fileW) / 2, top: (h - file) / 2, width: fileW, height: file,
          opacity: frames(v, [[0, 0, jump], [0.52, 1], [0.97, 1, jump], [0.98, 0], [1, 0]]),
          transform: [
            { translateY: frames(v, [[0, h * 0.3], [0.515, h * 0.3, rise], [0.57, -h * 0.06, fall], [0.61, 0], [0.75, 0], [0.85, -h * 0.02], [0.94, 0], [1, 0]]) },
            { rotate: turns(v, [[0, -200], [0.515, -200, rise], [0.57, 8, fall], [0.61, -4], [0.64, 0], [0.75, 0], [0.85, 2], [0.94, 0, fall], [0.975, 90], [1, 90]]) },
            { scale: frames(v, [[0, 0.01], [0.515, 0.01, rise], [0.57, 1.25, fall], [0.61, 0.94], [0.64, 1], [0.94, 1, fall], [0.975, 0.01], [1, 0.01]]) },
          ],
        }}>
        <Halo size={file * 1.9} w={fileW} h={file} />
        <FilePic kind="patch" label={t('guide.tagPatch')} h={file} />
      </Animated.View>
    </View>
  );
}

function Halo({ size, w, h }: { size: number; w: number; h: number }) {
  const { still } = useRoom();
  const v = useLoop(14000, still);
  return (
    <Animated.View style={{ position: 'absolute', left: (w - size) / 2, top: (h - size) / 2, width: size, height: size, transform: [{ rotate: turns(v, [[0, 0, ease.linear], [1, 360]]) }] }}>
      {[0, 1, 2, 3, 4, 5, 6].map((n) => (
        <View key={n} style={{ position: 'absolute', left: size * 0.46, top: 0, width: size * 0.08, height: size, backgroundColor: '#7CFFC433', transform: [{ rotate: `${(n * 180) / 7}deg` }] }} />
      ))}
    </Animated.View>
  );
}

/** His face near the screen: its light on him, the code on his glasses, the world rushing by. */
function Face({ w, h }: { w: number; h: number }) {
  const { w: room, h: tall, wide, still, k } = useRoom();
  const quick = useLoop(840, still);
  const rush = useLoop(1900, still);
  const hw = wide ? Math.min(room * 0.36, tall * 0.84) : Math.min(room * 0.76, tall * 0.86);
  const hh = hw / shapeOf('deez');
  const lens = { w: hw * 0.124, h: hh * 0.037 };
  const bit = lens.h * 0.3;
  return (
    <>
      {Array.from({ length: 11 }, (_, n) => {
        const wideness = w * (0.3 + ((n * 23) % 50) / 100);
        // Whole laps, so that the loop begins again unseen.
        const laps = 1 + (n % 3);
        const at = (n * 0.17) % 1;
        const stops = Array.from({ length: laps + 1 }, (_, i) => i - at).flatMap((s) => [[s, w, ease.linear], [s + 0.999, -wideness, jump]] as const).map(([a, x, e]) => [a / laps, x, e] as const);
        return (
          <Animated.View
            key={n}
            style={{ position: 'absolute', left: 0, top: h * (((n * 37 + 5) % 97) / 100), width: wideness, height: (n % 3 ? 3 : 6) * k, backgroundColor: '#A897FF', opacity: 0.5, transform: [{ translateX: frames(rush, stops) }] }}
          />
        );
      })}
      <Animated.View style={{ position: 'absolute', left: w * (wide ? 0.56 : 0.52) - hw / 2, top: h / 2 - hh * 0.18, transform: [{ translateY: frames(quick, [[0, 0, jump], [0.5, hh * 0.012, jump], [1, 0]]) }] }}>
        <Pic name="deez" h={hh} />
        {[0.374, 0.561].map((x) => (
          <View key={x} style={{ position: 'absolute', left: hw * x, top: hh * 0.194, width: lens.w, height: lens.h, overflow: 'hidden', backgroundColor: '#22E6FF44' }}>
            <Animated.View style={{ position: 'absolute', left: 0, right: 0, top: -lens.h * 0.6, transform: [{ translateY: frames(quick, [[0, 0, ease.linear], [1, bit * 2]]) }] }}>
              {[0, 1, 2, 3, 4, 5].map((n) => (
                <View key={n} style={{ height: bit * 0.55, marginBottom: bit * 0.45, width: `${[90, 55, 75, 40, 85, 60][n % 2 ? 1 : 0]}%`, backgroundColor: Colors.accent, opacity: 0.8 }} />
              ))}
            </Animated.View>
          </View>
        ))}
      </Animated.View>
      <Animated.View style={[StyleSheet.absoluteFill, { opacity: frames(quick, [[0, 1, jump], [0.3, 0.65, jump], [0.6, 0.9, jump], [0.8, 0.6, jump], [1, 1]]) }]}>
        {[0.5, 0.6, 0.7, 0.8].map((top) => (
          <View key={top} style={{ position: 'absolute', left: 0, right: 0, top: `${top * 100}%`, bottom: 0, backgroundColor: '#7CFFC414' }} />
        ))}
      </Animated.View>
    </>
  );
}

function Hands({ w, h }: { w: number; h: number }) {
  const { w: room, h: tall, wide, still, k } = useRoom();
  const lit = useLoop(2310, still, 0.5);
  const tap = useLoop(420, still);
  const move = useLoop(1680, still);
  const kw = wide ? room * 0.4 : Math.min(room * 0.92, tall * 1.2);
  const edge = 4 * k;
  const key = (kw - edge * 13) / 10;
  const hw = wide ? room * 0.1 : Math.min(room * 0.24, tall * 0.32);
  const hh = hw / shapeOf('typing');
  // Eleven groups of keys, each with its moment.
  const lights = Array.from({ length: 11 }, (_, n) => frames(lit, [[0, 1], [0.08, 1], [0.14, 0], [0.97, 0], [1, 1]], n / 11));
  const press = (a: number) => frames(tap, [[0, 0], [0.25, -hh * 0.13], [0.5, 0], [0.75, -hh * 0.13], [1, 0]], a);
  return (
    <>
      <View style={{ position: 'absolute', left: w * (wide ? 0.56 : 0.5) - kw / 2, top: h * (wide ? 0.36 : 0.5) - key * 1.45 - edge, width: kw, flexDirection: 'row', flexWrap: 'wrap', gap: edge, padding: edge, borderWidth: edge, borderColor: Colors.silhouette, backgroundColor: '#0F0A24' }}>
        {Array.from({ length: 30 }, (_, n) => (
          <View key={n} style={{ width: key - 0.05, height: key * 0.88, backgroundColor: Colors.primary, borderBottomWidth: edge, borderBottomColor: '#3A2390' }}>
            <Animated.View style={{ width: '100%', height: '100%', backgroundColor: Colors.accent, opacity: lights[(n * 7) % 11] }} />
          </View>
        ))}
      </View>
      {([[0.27, [[0, 0], [0.3, -0.34], [0.65, 0.22], [1, 0]], 0], [0.53, [[0, 0], [0.25, 0.3], [0.6, -0.2], [1, 0]], 0.2]] as const).map(([x, way, phase], n) => (
        <Animated.View
          key={x}
          style={{ position: 'absolute', left: w * x, top: h * (wide ? 0.33 : 0.44), transform: [{ translateX: frames(move, way.map(([a, d]) => [a, d * hw] as const)) }, { translateY: press(phase) }] }}>
          <Pic name="typing" h={hh} style={n ? { transform: [{ scaleX: -1 }] } : undefined} />
        </Animated.View>
      ))}
    </>
  );
}

function Screen({ w, h, v }: { w: number; h: number; v: Animated.Value }) {
  const { h: tall, wide, still, k } = useRoom();
  const scan = useLoop(2600, still);
  const size = wide ? Math.min(tall * 0.125, 58 * k) : Math.min(tall * 0.086, 34 * k);
  const top = h * (wide ? 0.27 : 0.16);
  const bar = tall * (wide ? 0.1 : 0.06);
  const line = 5 * k;
  const words = { fontFamily: Fonts.story, fontSize: size, lineHeight: size * 1.08, includeFontPadding: false };
  return (
    <>
      <View style={{ position: 'absolute', left: 0, right: 0, top, height: bar, backgroundColor: '#3F7FE0', flexDirection: 'row', alignItems: 'center', gap: 6 * k, paddingLeft: w * 0.16 }}>
        {['#FFFFFF', '#FFFFFF', '#FF8FA3'].map((c, n) => <View key={n} style={{ width: 9 * k, height: 9 * k, backgroundColor: c }} />)}
      </View>
      <View style={{ position: 'absolute', left: w * 0.16, right: w * 0.1, top: top + bar + tall * (wide ? 0.04 : 0.01), gap: tall * (wide ? 0.03 : 0.006) }}>
        {LINES.map((l) => {
          const step = (l.to - l.from) / l.it.length;
          return (
            <View key={l.en} style={{ flexDirection: 'row', alignItems: 'center' }}>
              <Text maxFontSizeMultiplier={1} numberOfLines={1} style={[words, { flex: 1, color: '#A9B6EE' }]}>{l.en}</Text>
              <Text maxFontSizeMultiplier={1} style={{ width: size * 1.1, fontSize: size * 0.4, color: '#A897FF' }}>▶</Text>
              <View style={{ flex: 1.15, flexDirection: 'row' }}>
                {[...l.it].map((letter, n) => {
                  const at = l.from + step * n;
                  return (
                    <View key={n}>
                      <Animated.Text maxFontSizeMultiplier={1} style={[words, { color: Colors.accent, opacity: frames(v, [[0, 0, jump], [at + step, 1], [0.97, 1, jump], [0.98, 0], [1, 0]]) }]}>{letter}</Animated.Text>
                      <Animated.View style={{ position: 'absolute', left: 0, top: size * 0.12, width: size * 0.35, height: size * 0.8, backgroundColor: Colors.accent, opacity: frames(v, [[0, 0, jump], [at, 1, jump], [at + step, 0], [1, 0]]) }} />
                    </View>
                  );
                })}
              </View>
            </View>
          );
        })}
      </View>
      {Array.from({ length: Math.ceil(h / line) }, (_, n) => (
        <View key={n} style={{ position: 'absolute', left: 0, right: 0, top: n * line, height: line * 0.35, backgroundColor: '#00000038' }} />
      ))}
      <Animated.View style={{ position: 'absolute', left: 0, right: 0, top: 0, height: h * 0.2, backgroundColor: '#FFFFFF12', transform: [{ translateY: frames(scan, [[0, -h * 0.2, ease.linear], [1, h]]) }] }} />
      <Animated.View style={[StyleSheet.absoluteFill, { backgroundColor: Colors.text, opacity: frames(v, [[0, 0], [0.5, 0], [0.52, 1], [0.57, 0], [1, 0]]) }]} />
    </>
  );
}

const styles = StyleSheet.create({
  scene: { ...StyleSheet.absoluteFill, overflow: 'hidden', backgroundColor: Colors.silhouette },
});
