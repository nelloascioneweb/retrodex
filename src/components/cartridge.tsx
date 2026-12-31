import type { ReactNode } from 'react';
import { Pressable, StyleSheet, Text, View } from 'react-native';

import { Badge } from '@/components/badge';
import { GameCover } from '@/components/game-cover';
import { Colors, Fonts, Radius, Spacing } from '@/constants/theme';

type Props = {
  title: string;
  /** "v4.1.1 · patch v1.6", when known. */
  version?: string | null;
  subtitle: string;
  /** Total play time, shown next to the badge. */
  playTime?: string | null;
  /** Replaces the subtitle, e.g. the state of the save in the cloud. */
  status?: ReactNode;
  cover?: string;
  /** Language label such as "ITA", when known. */
  badge?: string | null;
  /** Console label such as "GBA" ("RPG" for RPG Maker games). */
  system?: string | null;
  playLabel: string;
  disabled?: boolean;
  onPress: () => void;
  /** Opens the game's options (e.g. delete). */
  onLongPress?: () => void;
  /** Two in a row, with a visible options button: a mouse has no long press. */
  wide?: boolean;
  optionsLabel?: string;
};

/** A game shown as a pixel-art cartridge: notched shell, ridges, cover label. */
export function Cartridge({
  title,
  version,
  subtitle,
  playTime,
  status,
  cover,
  badge,
  system,
  playLabel,
  disabled,
  onPress,
  onLongPress,
  wide,
  optionsLabel,
}: Props) {
  // Two versions of a game can differ only in the last word: it must be seen.
  const long = title.length > 14;
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={`${playLabel} ${[title, version].filter(Boolean).join(', ')}`}
      disabled={disabled}
      onPress={onPress}
      onLongPress={onLongPress}
      style={({ pressed }) => [styles.shell, wide && styles.wide, pressed && styles.pressed, disabled && styles.disabled]}>
      {({ pressed }) => (
        <>
          <View style={styles.ridges}>
            {Array.from({ length: 9 }, (_, i) => (
              <View key={i} style={styles.ridge} />
            ))}
          </View>
          <View style={styles.notch} />
          <View style={styles.label}>
            <GameCover uri={cover} seed={title} style={styles.cover} />
            <View style={styles.text}>
              {/* Fixed rows, so every cartridge has the same size whatever the title. */}
              <Text
                style={[styles.title, long && (wide ? styles.titleLongWide : styles.titleLong)]}
                numberOfLines={!long ? 1 : wide ? 2 : 3}
                adjustsFontSizeToFit={!long}
                minimumFontScale={0.7}>
                {title.toUpperCase()}
              </Text>
              {!!version && (
                <Text style={styles.version} numberOfLines={1} adjustsFontSizeToFit minimumFontScale={0.8}>
                  {version}
                </Text>
              )}
              {status ?? (
                <Text style={styles.subtitle} numberOfLines={1}>
                  {subtitle}
                </Text>
              )}
              <View style={styles.infoRow}>
                {system && <Badge label={system} tone={system === 'RPG' ? 'muted' : 'main'} />}
                {badge && <Badge label={badge} />}
                {playTime && (
                  <Text style={styles.subtitle} numberOfLines={1}>
                    {playTime}
                  </Text>
                )}
              </View>
            </View>
            {wide && onLongPress && (
              <Pressable
                accessibilityRole="button"
                accessibilityLabel={`${optionsLabel} ${title}`}
                hitSlop={8}
                onPress={onLongPress}>
                <Text style={styles.more}>⋯</Text>
              </Pressable>
            )}
            <View style={[styles.play, pressed && styles.playPressed]}>
              <Text style={styles.playIcon}>▶</Text>
            </View>
          </View>
        </>
      )}
    </Pressable>
  );
}

const NOTCH = 22;

const styles = StyleSheet.create({
  wide: { flexBasis: '48%', flexGrow: 1, maxWidth: '49.2%' },
  more: { color: Colors.text, fontSize: 22, paddingHorizontal: Spacing.xs },
  shell: {
    backgroundColor: Colors.surfaceRaised,
    borderRadius: Radius.sm,
    paddingHorizontal: Spacing.sm + 2,
    paddingTop: Spacing.md,
    paddingBottom: Spacing.sm + 2,
    borderBottomWidth: 4,
    borderBottomColor: Colors.silhouette,
  },
  pressed: { backgroundColor: Colors.primaryStrong, transform: [{ translateY: 2 }] },
  disabled: { opacity: 0.5 },
  ridges: {
    position: 'absolute',
    top: 5,
    left: 36,
    flexDirection: 'row',
    gap: 4,
  },
  ridge: { width: 6, height: 3, backgroundColor: 'rgba(0,0,0,0.35)' },
  // Cut corner drawn as a triangle in the page colour.
  notch: {
    position: 'absolute',
    top: 0,
    right: 0,
    width: 0,
    height: 0,
    borderTopWidth: NOTCH,
    borderLeftWidth: NOTCH,
    borderTopColor: Colors.background,
    borderLeftColor: 'transparent',
  },
  label: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: Spacing.sm + 2,
    backgroundColor: Colors.silhouette,
    borderRadius: 6,
    padding: Spacing.sm,
    height: 100,
  },
  cover: { width: 96, height: 72, borderRadius: 3 },
  text: { flex: 1, height: 84, justifyContent: 'space-between' },
  infoRow: { flexDirection: 'row', alignItems: 'center', gap: Spacing.sm, height: 18 },
  title: { color: Colors.text, fontFamily: Fonts.labelBold, fontSize: 15, lineHeight: 20 },
  titleLong: { fontSize: 10, lineHeight: 12 },
  titleLongWide: { fontSize: 12, lineHeight: 15 },
  // Not the pixel letters: there a 4 and a 9 look alike, and with the patch it would not fit a phone.
  version: { color: Colors.accent, fontSize: 12, fontWeight: '700', lineHeight: 15 },
  subtitle: { color: Colors.textSecondary, fontSize: 12 },
  play: {
    width: 36,
    height: 36,
    borderRadius: 18,
    backgroundColor: Colors.accent,
    alignItems: 'center',
    justifyContent: 'center',
  },
  playPressed: { backgroundColor: Colors.text },
  playIcon: { color: Colors.silhouette, fontSize: 14, marginLeft: 2 },
});
