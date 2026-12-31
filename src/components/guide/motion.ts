import { useEffect, useRef, useState } from 'react';
import { Animated, Easing, Platform } from 'react-native';

export const NATIVE = Platform.OS !== 'web';

type Ease = (t: number) => number;
export const ease: Record<'css' | 'linear' | 'inOut' | 'back' | 'dash' | 'fall' | 'rise' | 'jump', Ease> = {
  css: Easing.bezier(0.25, 0.1, 0.25, 1),
  linear: (t) => t,
  inOut: Easing.bezier(0.4, 0, 0.2, 1),
  back: Easing.bezier(0.3, 1.6, 0.5, 1),
  dash: Easing.bezier(0.6, -0.3, 0.3, 1.3),
  fall: Easing.bezier(0.5, 0, 0.9, 0.6),
  rise: Easing.bezier(0.1, 0.6, 0.4, 1),
  /** Stays where it is, then jumps. */
  jump: (t) => (t < 1 ? 0 : 1),
};

/** [when (0-1), value, how it goes from here to the next one] */
type Stop = readonly [number, number, Ease?];

function at(stops: readonly Stop[], x: number): number {
  let i = stops.length - 1;
  while (i > 0 && stops[i][0] > x) i--;
  const [t0, v0, how = ease.css] = stops[i];
  const next = stops[i + 1];
  if (!next || x <= t0) return v0;
  return v0 + (next[1] - v0) * how((x - t0) / (next[0] - t0));
}

const SAMPLES = 100;

/**
 * What `f` gives for a value that goes evenly from 0 to 1: the native side knows
 * only straight lines between two points, so every curve becomes many of them.
 */
export function curve(v: Animated.Value, f: (x: number) => number): Animated.AnimatedInterpolation<number>;
export function curve(v: Animated.Value, f: (x: number) => number, unit: string): Animated.AnimatedInterpolation<string>;
export function curve(v: Animated.Value, f: (x: number) => number, unit?: string) {
  const inputRange = Array.from({ length: SAMPLES + 1 }, (_, i) => i / SAMPLES);
  const values = inputRange.map(f);
  return unit ? v.interpolate({ inputRange, outputRange: values.map((x) => x.toFixed(3) + unit) }) : v.interpolate({ inputRange, outputRange: values });
}

/** Keyframes. `phase` starts the loop from another moment. */
export const frames = (v: Animated.Value, stops: readonly Stop[], phase = 0) => curve(v, (x) => at(stops, phase ? (x + phase) % 1 : x));
export const turns = (v: Animated.Value, stops: readonly Stop[]) => curve(v, (x) => at(stops, x), 'deg');

/** Goes from 0 to 1 again and again. With reduced motion it stands at `rest`. */
export function useLoop(duration: number, still: boolean, rest = 0): Animated.Value {
  const [v] = useState(() => new Animated.Value(still ? rest : 0));
  useEffect(() => {
    if (still) {
      v.setValue(rest);
      return;
    }
    v.setValue(0);
    const loop = Animated.loop(Animated.timing(v, { toValue: 1, duration, easing: ease.linear, useNativeDriver: NATIVE }));
    loop.start();
    return () => loop.stop();
  }, [v, duration, still, rest]);
  return v;
}

type To = { duration?: number; delay?: number; easing?: Ease; still?: boolean; from?: number };

/** A value that follows `target`; the first time it starts there, or at `from`. */
export function useTo(target: number, { duration = 400, delay = 0, easing = ease.back, still = false, from }: To = {}): Animated.Value {
  const [v] = useState(() => new Animated.Value(still ? target : (from ?? target)));
  const how = useRef({ duration, delay, easing, still });
  useEffect(() => {
    how.current = { duration, delay, easing, still };
  });
  useEffect(() => {
    const h = how.current;
    const move = Animated.timing(v, {
      toValue: target,
      duration: h.still ? 0 : h.duration,
      // What goes away does not wait.
      delay: h.still || !target ? 0 : h.delay,
      easing: h.easing,
      useNativeDriver: NATIVE,
    });
    move.start();
    return () => move.stop();
  }, [v, target]);
  return v;
}

/** Once from 0 to 1, evenly, from when it appears. */
export function useOnce(duration: number, done?: () => void): Animated.Value {
  const [v] = useState(() => new Animated.Value(0));
  const end = useRef(done);
  useEffect(() => {
    end.current = done;
  });
  useEffect(() => {
    const move = Animated.timing(v, { toValue: 1, duration, easing: ease.linear, useNativeDriver: NATIVE });
    move.start(({ finished }) => {
      if (finished) end.current?.();
    });
    return () => move.stop();
  }, [v, duration]);
  return v;
}

/** Looks random, but is the same every time: 0 to 1. */
export const scatter = (n: number) => ((n * 7919 + 104729) % 997) / 997;
