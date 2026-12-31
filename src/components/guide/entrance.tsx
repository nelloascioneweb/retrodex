import type { ReactNode } from 'react';
import { Animated, StyleSheet, View } from 'react-native';

import { useRoom } from './kit';
import { curve, ease, frames, turns, useOnce } from './motion';
import type { ItemName } from './steps';
import { Colors } from '@/constants/theme';

type Stops = Parameters<typeof frames>[1];
type Box = { w: number; h: number };
const { fall, rise } = ease;

/** How long after it appears an item shows its details (tags, versions...). */
export const DETAILS: Record<ItemName, number> = { dragon: 420, console: 1150, win: 1300, rom: 60, patch: 620, fix: 700, later: 1000, keys: 900, deez: 0 };

/** Moves `children`, `box` large, and turns and stretches them with the feet on the ground. */
function Feet({ v, box, x, y, sx, sy, turn, fade, children }: { v: Animated.Value; box: Box; x?: Stops; y?: Stops; sx?: Stops; sy?: Stops; turn?: Stops; fade?: Stops; children: ReactNode }) {
  const none: Stops = [[0, 0]];
  const one: Stops = [[0, 1]];
  const down = box.h / 2;
  return (
    <Animated.View
      style={{
        opacity: frames(v, fade ?? one),
        transform: [
          { translateX: frames(v, x ?? none) },
          { translateY: frames(v, y ?? none) },
          { translateY: down },
          { rotate: turns(v, turn ?? none) },
          { scaleX: frames(v, sx ?? one) },
          { scaleY: frames(v, sy ?? one) },
          { translateY: -down },
        ],
      }}>
      {children}
    </Animated.View>
  );
}

const Standing = ({ children, style }: { children: ReactNode; style?: object }) => (
  <Animated.View style={[styles.standing, style]}>{children}</Animated.View>
);

/** Each thing has its own way in: only the dragon comes out of the thrown cartridge. */
export function Entrance({ item, box, children }: { item: ItemName; box: Box; children: ReactNode }) {
  const props = { box, children };
  if (item === 'deez') return <Walks {...props} />;
  if (item === 'console') return <Falls {...props} />;
  if (item === 'win') return <JumpsOut {...props} />;
  if (item === 'patch') return <Slaps {...props} />;
  if (item === 'fix') return <Flickers {...props} />;
  if (item === 'later') return <Rolls {...props} />;
  if (item === 'dragon') return <Pops {...props} />;
  // The two games and the keys come in one by one (Races, Drops).
  return <Standing>{children}</Standing>;
}
type Props = { box: Box; children: ReactNode };

function Pops({ children }: Props) {
  const v = useOnce(750);
  return (
    <Standing
      style={{
        transform: [
          { scaleX: frames(v, [[0, 0.05], [0.45, 1.18], [0.7, 0.95], [1, 1]]) },
          { scaleY: frames(v, [[0, 0.05], [0.45, 1.1], [0.7, 1.04], [1, 1]]) },
        ],
      }}>
      {children}
    </Standing>
  );
}

/** Six steps, from the right. */
function Walks({ children }: Props) {
  const { w, h } = useRoom();
  const v = useOnce(1100);
  const swing = (x: number) => Math.sin(x * Math.PI * 6);
  return (
    <Standing
      style={{
        transform: [
          { translateX: curve(v, (x) => w * 0.75 * (1 - x)) },
          { translateY: curve(v, (x) => -Math.abs(swing(x)) * h * 0.02) },
          { rotate: curve(v, (x) => swing(x) * 2, 'deg') },
        ],
      }}>
      {children}
    </Standing>
  );
}

/** From the sky, and bounces. */
function Falls({ box, children }: Props) {
  const { h } = useRoom();
  const v = useOnce(1050);
  return (
    <>
      <Standing>
        <Feet
          v={v} box={box}
          y={[[0, -h, fall], [0.42, 0, rise], [0.6, -h * 0.14, fall], [0.78, 0, rise], [0.88, -h * 0.03, fall], [1, 0]]}
          turn={[[0, -14, fall], [0.42, 0, rise], [0.6, 4, fall], [0.78, 0], [1, 0]]}
          sx={[[0, 1], [0.38, 1], [0.42, 1.22, rise], [0.6, 0.94, fall], [0.78, 1.1, rise], [0.88, 1], [1, 1]]}
          sy={[[0, 1], [0.38, 1], [0.42, 0.74, rise], [0.6, 1.08, fall], [0.78, 0.9, rise], [0.88, 1], [1, 1]]}>
          {children}
        </Feet>
      </Standing>
      <Dust after={430} big={1.2} />
      <Dust after={810} big={0.6} />
    </>
  );
}

/** A window opens on the ground and the file jumps out of it, head over heels. */
function JumpsOut({ box, children }: Props) {
  const { k } = useRoom();
  const v = useOnce(1450);
  // The file takes 1300 of the 1450 ms.
  const at = (x: number) => x * 0.9;
  const w = box.w * 1.9;
  const h = box.h * 0.88;
  const line = { height: h * 0.08, marginBottom: h * 0.06, backgroundColor: '#C3D4F7' };
  return (
    <>
      <Animated.View
        style={{
          position: 'absolute', left: -w / 2, bottom: 0, width: w, height: h, overflow: 'hidden', backgroundColor: '#EAF1FF', borderWidth: 4 * k, borderColor: Colors.silhouette, borderRadius: 6 * k,
          opacity: frames(v, [[0, 1, ease.jump], [0.995, 0]]),
          transform: [
            { scaleX: frames(v, [[0, 0.1, rise], [0.12, 1.06], [0.26, 1.04], [0.34, 1], [0.78, 1, fall], [0.92, 1.06, fall], [1, 0]]) },
            { scaleY: frames(v, [[0, 0.02], [0.12, 0.06, rise], [0.26, 1.05], [0.34, 1], [0.78, 1, fall], [0.92, 0.05], [1, 0.02]]) },
          ],
        }}>
        <View style={{ flexDirection: 'row', justifyContent: 'flex-end', gap: 4 * k, padding: 6 * k, marginBottom: h * 0.1, backgroundColor: '#3F7FE0', borderBottomWidth: 4 * k, borderColor: Colors.silhouette }}>
          {['#FFFFFF', '#FFFFFF', '#FF8FA3'].map((c, i) => <View key={i} style={{ width: 9 * k, height: 9 * k, backgroundColor: c }} />)}
        </View>
        <View style={{ paddingHorizontal: 10 * k }}>
          <View style={line} />
          <View style={[line, { width: '70%' }]} />
          <View style={[line, { width: '45%' }]} />
        </View>
      </Animated.View>
      <Standing
        style={{
          transform: [
            { translateY: frames(v, [[0, -box.h * 0.25], [at(0.34), -box.h * 0.25, rise], [at(0.6), -box.h * 1.05, fall], [at(0.84), 0, rise], [at(0.93), -box.h * 0.07, fall], [at(1), 0], [1, 0]]) },
            { rotate: turns(v, [[0, 0], [at(0.34), 0, rise], [at(0.6), -200, fall], [at(0.84), -360], [1, -360]]) },
            { scaleX: frames(v, [[0, 0], [at(0.34), 0.15, rise], [at(0.6), 0.95, fall], [at(0.84), 1.2, rise], [at(0.93), 0.97], [at(1), 1], [1, 1]]) },
            { scaleY: frames(v, [[0, 0], [at(0.34), 0.15, rise], [at(0.6), 1.1, fall], [at(0.84), 0.78, rise], [at(0.93), 1.04], [at(1), 1], [1, 1]]) },
          ],
        }}>
        {children}
      </Standing>
      <Dust after={1080} big={0.9} />
    </>
  );
}

/** From very near, like a sticker slapped on. */
function Slaps({ box, children }: Props) {
  const { k } = useRoom();
  const v = useOnce(950);
  const ring = box.w * 0.9;
  return (
    <>
      <Standing
        style={{
          opacity: frames(v, [[0, 0], [0.15, 1], [1, 1]]),
          transform: [
            { translateY: frames(v, [[0, -box.h * 0.6, fall], [0.47, 0], [1, 0]]) },
            { rotate: turns(v, [[0, -50, fall], [0.47, 9, rise], [0.64, -5], [0.8, 2], [0.95, 0], [1, 0]]) },
            { scale: frames(v, [[0, 4.6, fall], [0.2, 3.6, fall], [0.47, 0.8, rise], [0.64, 1.12], [0.8, 0.97], [0.95, 1], [1, 1]]) },
          ],
        }}>
        {children}
      </Standing>
      <Animated.View
        style={{
          position: 'absolute', left: -ring / 2, bottom: box.h / 2 - ring / 2, width: ring, height: ring, borderRadius: ring, borderWidth: 6 * k, borderColor: Colors.accent,
          opacity: frames(v, [[0, 0, ease.jump], [0.45, 1, rise], [1, 0]]),
          transform: [{ scale: frames(v, [[0, 0.3], [0.45, 0.3, rise], [1, 2.6]]) }],
        }}
      />
    </>
  );
}

/** Broken from the start: here, there, then in its place. */
function Flickers({ box, children }: Props) {
  const v = useOnce(760);
  const places = [[-0.9, 0.35], [0.5, -0.5], [-0.35, -0.25], [0.8, 0.1], [-0.2, -0.6], [0.25, 0.2], [-0.08, 0], [0, 0]];
  const each = (f: (p: number[], i: number) => number): Stops => places.map((p, i) => [i / 7, i < 7 ? f(p, i) : f([0, 0], 7), ease.jump] as const);
  return (
    <Standing
      style={{
        opacity: frames(v, each((_, i) => (i % 2 && i < 7 ? 0.35 : 1))),
        transform: [
          { translateX: frames(v, each(([x]) => x * box.w)) },
          { translateY: frames(v, each(([, y]) => y * box.w * 0.5)) },
          { rotate: turns(v, each((_, i) => (i === 7 ? 0 : i % 2 ? 14 : -14))) },
          { scaleX: frames(v, each((_, i) => (i === 7 ? 1 : 0.7 + i * 0.05))) },
          { scaleY: frames(v, each((_, i) => (i === 7 || i % 3 ? 1 : 0.6))) },
        ],
      }}>
      {children}
    </Standing>
  );
}

/** From the right, over and over, and stops on its feet. */
function Rolls({ box, children }: Props) {
  const { w } = useRoom();
  const v = useOnce(1050);
  const way = (x: number) => 1 - (1 - Math.min(1, x / 0.9)) ** 2;
  return (
    <>
      <Standing
        style={{
          transform: [
            { translateX: curve(v, (x) => w * 0.6 * (1 - way(x))) },
            { translateY: curve(v, (x) => -Math.abs(Math.sin(way(x) * 4 * Math.PI)) * box.h * 0.14) },
            { rotate: curve(v, (x) => 720 * (1 - way(x)) - (x > 0.9 ? Math.sin(((x - 0.9) / 0.1) * Math.PI) * 9 : 0), 'deg') },
          ],
        }}>
        {children}
      </Standing>
      <Dust after={900} big={0.8} />
    </>
  );
}

/** GBA and DS run at each other, one from each side, and bump. */
export function Races({ on, from, box, children }: { on: boolean; from: 1 | -1; box: Box; children: ReactNode }) {
  return on ? <Racing from={from} box={box}>{children}</Racing> : children;
}
function Racing({ from: d, box, children }: Props & { from: 1 | -1 }) {
  const { w, k } = useRoom();
  const v = useOnce(1000);
  return (
    <Feet
      v={v} box={box}
      x={[[0, d * w, fall], [0.5, 0, rise], [0.68, d * 26 * k, fall], [0.84, 0], [1, 0]]}
      y={[[0, 0], [0.5, 0, rise], [0.68, -box.h * 0.16, fall], [0.84, 0], [1, 0]]}
      turn={[[0, d * 12, fall], [0.46, d * 12], [0.5, 0, rise], [0.68, d * 12, fall], [0.84, 0], [1, 0]]}
      sx={[[0, 1], [0.44, 1], [0.5, 0.8, rise], [0.68, 1, fall], [0.84, 1.08, rise], [1, 1]]}
      sy={[[0, 1], [0.44, 1], [0.5, 1.1, rise], [0.68, 1, fall], [0.84, 0.93, rise], [1, 1]]}>
      {children}
    </Feet>
  );
}

/** The flash between two things that bump: three squares, one over the other. */
export function Bump({ size, after }: { size: number; after: number }) {
  const v = useOnce(after + 420);
  const a = after / (after + 420);
  return (
    <Animated.View
      pointerEvents="none"
      style={{ width: size, height: size, opacity: frames(v, [[0, 0, ease.jump], [a, 1], [1, 1]]), transform: [{ scale: frames(v, [[0, 0], [a, 0, rise], [a + (1 - a) * 0.4, 1.1], [1, 0]]) }, { rotate: turns(v, [[0, 0], [a, 0], [1, 40]]) }] }}>
      {[0, 30, 60].map((r) => (
        <View key={r} style={{ position: 'absolute', left: size * 0.17, top: size * 0.17, width: size * 0.66, height: size * 0.66, backgroundColor: Colors.text, transform: [{ rotate: `${r}deg` }] }} />
      ))}
    </Animated.View>
  );
}

/** A key that drops from above, after the one before. */
export function Drops({ on, order, box, children }: { on: boolean; order: number; box: Box; children: ReactNode }) {
  return on ? <Dropping order={order} box={box}>{children}</Dropping> : children;
}
function Dropping({ order, box, children }: Props & { order: number }) {
  const { h } = useRoom();
  const wait = order * 220;
  const v = useOnce(wait + 620);
  const at = (x: number) => (wait + x * 620) / (wait + 620);
  return (
    <Feet
      v={v} box={box}
      y={[[0, -h], [at(0), -h, fall], [at(0.6), 0, rise], [at(0.8), -box.h * 0.14, fall], [1, 0]]}
      turn={[[0, order ? 20 : -20], [at(0), order ? 20 : -20, fall], [at(0.6), 0], [1, 0]]}
      sx={[[0, 1], [at(0.5), 1], [at(0.6), 1.15, rise], [at(0.8), 1], [1, 1]]}
      sy={[[0, 1], [at(0.5), 1], [at(0.6), 0.8, rise], [at(0.8), 1], [1, 1]]}>
      {children}
    </Feet>
  );
}

/** Little clouds at the feet, to both sides. */
export function Dust({ after, big }: { after: number; big: number }) {
  const { k } = useRoom();
  const v = useOnce(after + 620);
  const a = after / (after + 620);
  return (
    <>
      {Array.from({ length: 8 }, (_, i) => {
        const side = i % 2 ? 1 : -1;
        const size = (9 + (i % 3) * 5) * big * k;
        return (
          <Animated.View
            key={i}
            style={{
              position: 'absolute', left: -size / 2, bottom: 0, width: size, height: size, backgroundColor: i % 3 ? '#E9E2FF' : '#C4B6FF',
              opacity: frames(v, [[0, 0, ease.jump], [a, 1, rise], [1, 0]]),
              transform: [
                { translateX: frames(v, [[0, side * 20 * k], [a, side * 20 * k, rise], [1, side * (60 + i * 13) * big * k]]) },
                { translateY: frames(v, [[0, 0], [a, 0, rise], [1, -(14 + i * 5) * k]]) },
                { scale: frames(v, [[0, 0.4], [a, 0.4, rise], [1, 1.2]]) },
              ],
            }}
          />
        );
      })}
    </>
  );
}

const styles = StyleSheet.create({
  standing: { position: 'absolute', bottom: 0, left: -400, width: 800, alignItems: 'center' },
});
