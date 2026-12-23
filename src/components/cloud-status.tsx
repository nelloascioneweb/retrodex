import { Image } from 'expo-image';
import { useTranslation } from 'react-i18next';
import { StyleSheet, Text, View } from 'react-native';

import type { CloudState } from '@/cloud/cloud';
import { Colors, Fonts } from '@/constants/theme';

type Status = 'Ok' | 'Wait' | 'Pick' | 'New' | 'None' | 'Off' | 'Expired';

/** What to say next to a game; null when the player has no account. */
export function cloudStatus(cloud: CloudState, path: string): Status | null {
  if (!cloud.account) return null;
  if (cloud.expired) return 'Expired';
  if (!cloud.auto) return 'Off';
  const s = cloud.games[path];
  return s ? ((s[0].toUpperCase() + s.slice(1)) as Status) : null;
}

/** Small cloud with a few words: is this game's save in the cloud? */
export function CloudStatus({ status, short }: { status: Status; short?: boolean }) {
  const { t } = useTranslation();
  const color =
    status === 'Ok' || status === 'New'
      ? Colors.accent
      : status === 'Pick' || status === 'Expired'
        ? Colors.text
        : Colors.textSecondary;
  return (
    <View style={styles.row}>
      <Image source={require('@/assets/images/cloud.svg')} style={styles.icon} tintColor={color} contentFit="contain" />
      <Text style={[styles.text, { color }]} numberOfLines={1}>
        {t(`cloud.${short ? 'short' : 'chip'}${status}`)}
      </Text>
    </View>
  );
}

const styles = StyleSheet.create({
  row: { flexDirection: 'row', alignItems: 'center', gap: 6, flexShrink: 1 },
  icon: { width: 18, height: 10 },
  text: { fontFamily: Fonts.label, fontSize: 12, flexShrink: 1 },
});
