import { Image } from 'expo-image';
import { createContext, useContext, useEffect, useState, type ReactNode } from 'react';
import { Animated, Platform, Pressable, StyleSheet, Text, View, type StyleProp, type TextStyle, type ViewStyle } from 'react-native';

import { ease, frames, useLoop } from './motion';
import { Colors, Fonts } from '@/constants/theme';

/** The room a scene has, and how big things are drawn in it. */
export type Room = { w: number; h: number; k: number; wide: boolean; still: boolean };
const RoomContext = createContext<Room>({ w: 360, h: 360, k: 1, wide: false, still: true });
export const RoomProvider = RoomContext.Provider;
export const useRoom = () => useContext(RoomContext);

export const Paper = { paper: '#F3EFFF', ink: '#1D1145', strong: '#5128D6', pink: '#FF8FA3', night: '#1A1050', day: '#4A30BD' } as const;

const PICTURES = {
  host: [require('@/assets/images/guide/host.png'), 48 / 82],
  hostBlink: [require('@/assets/images/guide/host-blink.png'), 48 / 82],
  deez: [require('@/assets/images/guide/deez.png'), 48 / 82],
  deezBlink: [require('@/assets/images/guide/deez-blink.png'), 48 / 82],
  typing: [require('@/assets/images/guide/typing.png'), 14 / 20],
  dragon: [require('@/assets/images/guide/dragon.png'), 28 / 26],
  dragonBlink: [require('@/assets/images/guide/dragon-blink.png'), 28 / 26],
  cart: [require('@/assets/images/guide/cart.png'), 16 / 14],
  console: [require('@/assets/images/guide/console.png'), 20 / 21],
  folder: [require('@/assets/images/guide/folder.png'), 18 / 13],
  cloud: [require('@/assets/images/guide/cloud.png'), 18 / 10],
  chat: [require('@/assets/images/guide/chat.png'), 14 / 11],
  photo: [require('@/assets/images/guide/photo.png'), 14 / 10],
  save: [require('@/assets/images/guide/save.png'), 1],
  hand: [require('@/assets/images/guide/hand.png'), 1],
  glitch: [require('@/assets/images/guide/glitch.png'), 16 / 11],
  check: [require('@/assets/images/guide/check.png'), 1],
  rays: [require('@/assets/images/guide/rays.png'), 1],
  game: [require('@/assets/images/guide/file-game.png'), 14 / 17],
  patch: [require('@/assets/images/guide/file-patch.png'), 14 / 17],
  bat: [require('@/assets/images/guide/file-bat.png'), 14 / 17],
  gba: [require('@/assets/images/guide/file-gba.png'), 14 / 17],
  ds: [require('@/assets/images/guide/file-ds.png'), 14 / 17],
} as const;
export type PictureName = keyof typeof PICTURES;

/** Width over height. */
export const shapeOf = (name: PictureName): number => PICTURES[name][1];

export function Pic({ name, h, w, style }: { name: PictureName; h?: number; w?: number; style?: StyleProp<ViewStyle> }) {
  const [source, shape] = PICTURES[name];
  const height = h ?? (w ?? 0) / shape;
  return (
    <View pointerEvents="none" style={[{ height, width: height * shape }, style]}>
      <Image source={source} style={StyleSheet.absoluteFill} contentFit="fill" accessibilityIgnoresInvertColors />
    </View>
  );
}

/** Someone who closes the eyes now and then. */
export function Blinking({ name, h }: { name: 'host' | 'deez' | 'dragon'; h: number }) {
  const { still } = useRoom();
  const [shut, setShut] = useState(false);
  useEffect(() => {
    if (still) return;
    let timer: ReturnType<typeof setTimeout>;
    const open = () => {
      setShut(false);
      timer = setTimeout(close, 1900 + Math.random() * 2600);
    };
    const close = () => {
      setShut(true);
      timer = setTimeout(open, 130);
    };
    timer = setTimeout(close, 900);
    return () => clearTimeout(timer);
  }, [still]);
  return (
    <View style={{ height: h, width: h * shapeOf(name) }}>
      <Pic name={name} h={h} />
      {/* Always there: a picture that loads late would make them disappear. */}
      <Pic name={`${name}Blink`} h={h} style={[StyleSheet.absoluteFill, { opacity: shut ? 1 : 0 }]} />
    </View>
  );
}

/** Breathing, with the feet on the ground. */
export function Bob({ children, h }: { children: ReactNode; h: number }) {
  const { still } = useRoom();
  const v = useLoop(2600, still);
  const y = frames(v, [[0, 1], [0.5, 0.985], [1, 1]]);
  return (
    <Animated.View
      style={{
        transform: [
          { translateY: frames(v, [[0, 0], [0.5, h * 0.0075], [1, 0]]) },
          { scaleX: frames(v, [[0, 1], [0.5, 1.015], [1, 1]]) },
          { scaleY: y },
        ],
      }}>
      {children}
    </Animated.View>
  );
}

export function Shadow({ w, h }: { w: number; h: number }) {
  return (
    <View
      style={{ position: 'absolute', left: -w * 0.06, width: w * 1.12, bottom: -h * 0.03, height: h * 0.07, borderRadius: w, backgroundColor: '#160B3A80' }}
    />
  );
}

/** A word on its own coloured plate. */
export function Tag({ children, bad, size, style }: { children: string; bad?: boolean; size?: number; style?: StyleProp<ViewStyle> }) {
  const { k, wide } = useRoom();
  const s = size ?? (wide ? 21 : 14) * k;
  return (
    <View style={[{ backgroundColor: bad ? Paper.pink : Colors.accent, borderWidth: 3 * k, borderColor: Colors.silhouette, borderRadius: 8 * k, paddingHorizontal: s * 0.5, paddingVertical: s * 0.35 }, style]}>
      <Text maxFontSizeMultiplier={1} numberOfLines={1} style={{ fontFamily: Fonts.labelBold, fontSize: s, lineHeight: s * 1.2, color: Colors.silhouette, includeFontPadding: false }}>
        {children}
      </Text>
    </View>
  );
}

/** A file with its name on the band. */
export function FilePic({ kind, label, h }: { kind: 'game' | 'patch' | 'gba' | 'ds'; label: string; h: number }) {
  const w = h * shapeOf(kind);
  return (
    <View style={{ width: w, height: h }}>
      <Pic name={kind} h={h} />
      <View style={{ position: 'absolute', left: 0, right: 0, top: h * 0.46, height: h * 0.28, alignItems: 'center', justifyContent: 'center' }}>
        <Text
          maxFontSizeMultiplier={1}
          numberOfLines={1}
          style={{ fontFamily: Fonts.labelBold, color: Colors.text, includeFontPadding: false, fontSize: Math.min(h * 0.155, (w * 0.86) / (label.length * 0.78)) }}>
          {label}
        </Text>
      </View>
    </View>
  );
}

type ButtonProps = {
  label: string;
  onPress?: () => void;
  second?: boolean;
  disabled?: boolean;
  /** Only drawn: the pretend app. */
  size?: number;
  height?: number;
  spoken?: string;
  style?: StyleProp<ViewStyle>;
  textStyle?: StyleProp<TextStyle>;
};

/** The buttons of the tutorial. Without `onPress` it is only the drawing of one. */
export function GuideButton({ label, onPress, second, disabled, size = 16, height = 50, spoken, style, textStyle }: ButtonProps) {
  const { k } = useRoom();
  const look = (pressed: boolean): StyleProp<ViewStyle> => [
    {
      minHeight: height * k,
      borderRadius: 14 * k,
      paddingHorizontal: 12 * k,
      alignItems: 'center',
      justifyContent: 'center',
      backgroundColor: second ? Colors.surfaceRaised : Colors.accent,
      borderColor: second ? Colors.primary : Colors.accentShadow,
      borderWidth: second ? 1 : 0,
      borderBottomWidth: 4 * k,
      opacity: disabled ? 0.35 : 1,
    },
    pressed && { transform: [{ translateY: 3 }], borderBottomWidth: 1 },
    style,
  ];
  const text = (
    <Text
      maxFontSizeMultiplier={1}
      numberOfLines={2}
      adjustsFontSizeToFit={Platform.OS !== 'web'}
      minimumFontScale={0.7}
      style={[{ fontFamily: Fonts.labelBold, fontSize: size * k, lineHeight: size * k * 1.15, textAlign: 'center', color: second ? Colors.text : Colors.silhouette }, textStyle]}>
      {label}
    </Text>
  );
  if (!onPress) return <View style={look(false)}>{text}</View>;
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={spoken ?? label}
      accessibilityState={{ disabled: !!disabled }}
      disabled={disabled}
      onPress={onPress}
      style={({ pressed }) => look(pressed)}>
      {text}
    </Pressable>
  );
}

/** Comes in from below; the next ones a little later. */
export function Rise({ children, order = 0, style }: { children: ReactNode; order?: number; style?: StyleProp<ViewStyle> }) {
  const { still } = useRoom();
  const [v] = useState(() => new Animated.Value(still ? 1 : 0));
  useEffect(() => {
    const move = Animated.timing(v, { toValue: 1, duration: 500, delay: order * 100, easing: ease.linear, useNativeDriver: Platform.OS !== 'web' });
    move.start();
    return () => move.stop();
  }, [v, order]);
  return (
    <Animated.View style={[style, { opacity: v, transform: [{ translateY: frames(v, [[0, 40, ease.back], [1, 0]]) }] }]}>
      {children}
    </Animated.View>
  );
}
