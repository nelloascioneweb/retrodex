import { Image } from 'expo-image';
import { useState } from 'react';
import { StyleSheet, View, type ViewStyle } from 'react-native';

import { desktopBridge } from '../../modules/retrodex-engine';

type Props = {
  /** Absolute path of the game's title-screen image, if it has one. */
  uri?: string;
  /** Used to pick a stable placeholder palette when there is no image. */
  seed: string;
  style?: ViewStyle;
};

/** Paths can hold spaces (iOS: "Application Support"): encode them. The Windows app serves its pictures itself. */
function imageAddress(path: string): string {
  if (desktopBridge()) return `/_picture/${encodeURIComponent(path)}`;
  return path.startsWith('file://') ? path : `file://${encodeURI(path)}`;
}

/**
 * Game cover: the game's own title screen, or a pixel-art night landscape
 * generated from the title so every game still looks different.
 */
export function GameCover({ uri, seed, style }: Props) {
  const [failed, setFailed] = useState(false);
  return (
    <View style={[styles.frame, style]}>
      {uri && !failed ? (
        <Image
          source={{ uri: imageAddress(uri) }}
          style={StyleSheet.absoluteFill}
          contentFit="cover"
          transition={150}
          onError={() => setFailed(true)}
          accessibilityIgnoresInvertColors
        />
      ) : (
        <Placeholder seed={seed} />
      )}
    </View>
  );
}

const PALETTES = [
  { sky: ['#1A1050', '#3A2390', '#7A62F0'], back: '#2A1A66', front: '#160B3A', moon: '#7CFFC4' },
  { sky: ['#0B2A4A', '#1F5F8F', '#9FD8F0'], back: '#C8E6F5', front: '#5A8FB5', moon: '#FFF6C8' },
  { sky: ['#2A0614', '#6E1230', '#E0405A'], back: '#40102A', front: '#1A0410', moon: '#FFD0A0' },
  { sky: ['#10301A', '#2D6A3A', '#A6E07A'], back: '#1D4A28', front: '#0E2414', moon: '#FFFFFF' },
  { sky: ['#2B1A05', '#7A4A12', '#F0B040'], back: '#4A2C0C', front: '#1E1204', moon: '#FFF2D0' },
] as const;

const COLUMNS = 24;

function generator(seed: number) {
  let r = seed % 2147483647 || 1;
  return () => (r = (r * 16807) % 2147483647) / 2147483647;
}

function hash(text: string): number {
  let h = 2166136261;
  for (let i = 0; i < text.length; i++) h = Math.imul(h ^ text.charCodeAt(i), 16777619);
  return h >>> 0;
}

function Placeholder({ seed }: { seed: string }) {
  const h = hash(seed);
  const p = PALETTES[h % PALETTES.length];
  const phase = (h % 1000) / 100;
  const random = generator(h);
  const stars = Array.from({ length: 14 }, () => ({ x: random() * 96, y: random() * 40 }));
  const ridge = (base: number, amp: number, ph: number) =>
    Array.from({ length: COLUMNS }, (_, i) =>
      Math.round(base + amp * Math.abs(Math.sin(i * 0.45 + ph)) + (amp / 2) * Math.sin(i * 1.2 + ph * 2))
    );
  return (
    <View style={StyleSheet.absoluteFill}>
      <View style={[styles.band, { top: 0, height: '34%', backgroundColor: p.sky[0] }]} />
      <View style={[styles.band, { top: '34%', height: '28%', backgroundColor: p.sky[1] }]} />
      <View style={[styles.band, { top: '62%', bottom: 0, backgroundColor: p.sky[2] }]} />
      {stars.map((s, i) => (
        <View key={i} style={[styles.star, { left: `${s.x}%`, top: `${s.y}%` }]} />
      ))}
      <View style={[styles.moon, { backgroundColor: p.moon }]} />
      <Ridge heights={ridge(34, 22, phase)} color={p.back} />
      <Ridge heights={ridge(20, 14, phase + 1)} color={p.front} />
    </View>
  );
}

function Ridge({ heights, color }: { heights: number[]; color: string }) {
  return (
    <View style={styles.ridge}>
      {heights.map((height, i) => (
        <View key={i} style={{ flex: 1, height: `${height}%`, backgroundColor: color }} />
      ))}
    </View>
  );
}

const styles = StyleSheet.create({
  frame: { overflow: 'hidden', backgroundColor: '#160B3A' },
  band: { position: 'absolute', left: 0, right: 0 },
  star: { position: 'absolute', width: 3, height: 3, backgroundColor: '#FFFFFF' },
  moon: { position: 'absolute', right: '18%', top: '12%', width: '14%', aspectRatio: 1, borderRadius: 999 },
  ridge: {
    ...StyleSheet.absoluteFill,
    flexDirection: 'row',
    alignItems: 'flex-end',
  },
});
