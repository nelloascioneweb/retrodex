import { useEffect, useMemo, useRef, useState } from 'react';
import { Animated, StyleSheet, Text, View, type TextStyle } from 'react-native';

import { GuideButton, Paper, Pic, useRoom } from './kit';
import { ease, frames, useLoop, useTo } from './motion';
import type { Who } from './steps';
import { Colors, Fonts } from '@/constants/theme';

/** What a big text in the phone's settings can add: the box has to leave room to the scene. */
const GROWS = 1.15;

/** `*this*` stands out. The part after `upTo` is there but unseen: the lines never move. */
function Words({ text, upTo = Infinity, style }: { text: string; upTo?: number; style: TextStyle }) {
  const parts = text.split('*').map((words, i, all) => ({ words, from: all.slice(0, i).join('').length, strong: i % 2 === 1 }));
  return (
    <Text maxFontSizeMultiplier={GROWS} style={style}>
      {parts.map(({ words, from, strong }) => {
        const seen = Math.max(0, Math.min(words.length, upTo - from));
        return (
          <Text key={from + (strong ? 's' : '')} style={strong && { color: Paper.strong }}>
            {words.slice(0, seen)}
            {seen < words.length && <Text style={{ color: 'transparent' }}>{words.slice(seen)}</Text>}
          </Text>
        );
      })}
    </Text>
  );
}
export const plain = (text: string) => text.replaceAll('*', '');

/** Written one letter after the other; `whole` writes the rest at once. */
function Typed({ text, whole, done, style }: { text: string; whole: boolean; done: () => void; style: TextStyle }) {
  const length = plain(text).length;
  const [n, setN] = useState(0);
  const all = whole || n >= length;
  const end = useRef(done);
  useEffect(() => {
    end.current = done;
  });
  useEffect(() => {
    if (all) {
      end.current();
      return;
    }
    const start = Date.now();
    const timer = setInterval(() => setN(Math.floor((Date.now() - start) / 17)), 34);
    return () => clearInterval(timer);
  }, [all]);
  return <Words text={text} upTo={all ? Infinity : n} style={style} />;
}

type Props = {
  who: Who;
  name: string;
  /** The face in the corner, where the scene does not show who speaks. */
  face: boolean;
  text: string;
  /** Changes when the text has to be written again. */
  turn: string;
  whole: boolean;
  written: () => void;
  /** All that this box will ever say: it is as tall as the longest. */
  all: string[];
  shake: Animated.Value;
  children: React.ReactNode;
};

export function Dialog({ who, name, face, text, turn, whole, written, all, shake, children }: Props) {
  const { k, wide, still } = useRoom();
  const size = (wide ? 29 : 25) * k;
  const say: TextStyle = { fontFamily: Fonts.story, fontSize: size, lineHeight: Math.round(size * 1.12), color: Paper.ink, letterSpacing: 0.2 };
  const shown = useTo(face ? 1 : 0, { duration: 350, still });
  const border = 4 * k;
  // Long names get smaller letters: they end before the face.
  const [room, setRoom] = useState(312 * k);
  const letters = Math.min(13.5 * k, (room - 114 * k) / (name.length * 0.71));
  return (
    <View style={{ width: '100%', maxWidth: (wide ? 860 : 560) * k, alignSelf: 'center', paddingHorizontal: 12 * k, paddingTop: 18 * k, paddingBottom: (wide ? 20 : 14) * k, zIndex: 6 }}>
      <Animated.View onLayout={(e) => setRoom(e.nativeEvent.layout.width)} style={{ transform: [{ translateX: frames(shake, [[0, 0], [0.2, -9], [0.4, 9], [0.6, -9], [0.8, 9], [1, 0]]) }] }}>
        <Animated.View style={{ position: 'absolute', right: 14 * k, top: -32 * k, width: 54 * k, height: 50 * k, overflow: 'hidden', borderWidth: border, borderColor: Colors.silhouette, borderRadius: 10 * k, backgroundColor: Colors.primary, transform: [{ translateY: shown.interpolate({ inputRange: [0, 1], outputRange: [40 * k, 0] }) }, { scale: shown }] }}>
          <Pic name={who} w={64 * k} style={{ marginLeft: -9 * k, marginTop: -9 * k }} />
        </Animated.View>
        <View style={{ borderWidth: border, borderColor: Colors.silhouette, borderRadius: 12 * k, backgroundColor: Colors.primary, padding: border }}>
          <View style={{ backgroundColor: Paper.paper, borderRadius: 5 * k, paddingHorizontal: (wide ? 24 : 16) * k, paddingTop: (wide ? 18 : 15) * k, paddingBottom: (wide ? 12 : 10) * k }}>
            <Tallest key={`${k} ${all.join()}`} texts={all} style={say}>
              {/* Read aloud whole, not letter by letter. */}
              <View accessible accessibilityLiveRegion="polite" accessibilityLabel={`${name}. ${plain(text)}`}>
                <Typed key={turn} text={text} whole={whole || still} done={written} style={say} />
              </View>
            </Tallest>
            <View style={{ flexDirection: 'row', gap: 10 * k, height: 52 * k, marginTop: 10 * k, alignItems: 'stretch' }}>{children}</View>
          </View>
        </View>
        <View style={{ position: 'absolute', left: 16 * k, top: -17 * k, borderWidth: border, borderColor: Colors.silhouette, borderRadius: 8 * k, backgroundColor: Colors.primaryStrong, paddingHorizontal: 9 * k, paddingVertical: 5 * k }}>
          <Text maxFontSizeMultiplier={1} numberOfLines={1} style={{ fontFamily: Fonts.labelBold, fontSize: letters, lineHeight: 17 * k, letterSpacing: -0.4, color: Colors.text }}>
            {name.toUpperCase()}
          </Text>
        </View>
      </Animated.View>
    </View>
  );
}

/** Measures all the texts once, unseen, then keeps the height of the longest. */
function Tallest({ texts, style, children }: { texts: string[]; style: TextStyle; children: React.ReactNode }) {
  const [width, setWidth] = useState(0);
  const [found, setFound] = useState({ width: 0, height: 0 });
  const heights = useRef<number[]>([]);
  const todo = useMemo(() => [...new Set(texts)], [texts]);
  const measured = found.width === width && width > 0;
  return (
    <View
      onLayout={(e) => {
        const now = Math.round(e.nativeEvent.layout.width);
        if (now === width) return;
        heights.current = [];
        setWidth(now);
      }}
      style={{ height: found.height || style.lineHeight! * 4 }}>
      {children}
      {width > 0 && !measured && (
        <View key={width} pointerEvents="none" accessibilityElementsHidden importantForAccessibility="no-hide-descendants" style={[styles.unseen, { width }]}>
          {todo.map((text, i) => (
            <View
              key={text}
              style={styles.one}
              onLayout={(e) => {
                heights.current[i] = e.nativeEvent.layout.height;
                if (heights.current.filter((h) => h > 0).length === todo.length) setFound({ width, height: Math.ceil(Math.max(...heights.current)) });
              }}>
              <Words text={text} style={style} />
            </View>
          ))}
        </View>
      )}
    </View>
  );
}

/** "Your turn", with the hand that taps. */
export function YourTurn({ label }: { label: string }) {
  const { k, still } = useRoom();
  const v = useLoop(1000, still, 0.5);
  return (
    <View style={{ flex: 1, flexDirection: 'row', alignItems: 'center', gap: 8 * k, paddingHorizontal: 4 * k }}>
      <Animated.View style={{ transform: [{ translateY: frames(v, [[0, 5], [0.5, -3], [1, 5]]) }] }}>
        <Pic name="hand" h={26 * k} />
      </Animated.View>
      <Text maxFontSizeMultiplier={1} numberOfLines={2} style={{ flex: 1, fontFamily: Fonts.labelBold, fontSize: 14 * k, lineHeight: 16 * k, color: Paper.strong }}>{label}</Text>
    </View>
  );
}

/** The button that goes on; its arrow moves. */
export function NextButton({ label, onPress }: { label: string; onPress: () => void }) {
  const { k, still } = useRoom();
  const v = useLoop(800, still);
  return (
    <View style={{ flex: 1 }}>
      <GuideButton label={`${label}  `} spoken={label} onPress={onPress} />
      <Animated.View pointerEvents="none" style={{ position: 'absolute', right: 16 * k, top: 0, bottom: 4 * k, justifyContent: 'center', transform: [{ translateX: frames(v, [[0, 0, ease.linear], [0.49, 0], [0.5, 5], [0.99, 5], [1, 0]]) }] }}>
        <Text maxFontSizeMultiplier={1} style={{ color: Colors.silhouette, fontSize: 15 * k }}>▶</Text>
      </Animated.View>
    </View>
  );
}

const styles = StyleSheet.create({
  unseen: { position: 'absolute', top: 0, left: 0, height: 0, opacity: 0 },
  one: { position: 'absolute', top: 0, left: 0, right: 0 },
});
