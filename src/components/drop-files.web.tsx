import { router } from 'expo-router';
import { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { StyleSheet, Text, View } from 'react-native';

import { desktopBridge } from '../../modules/retrodex-engine';
import { Colors, Fonts, Radius, Spacing } from '@/constants/theme';

/** Windows app: a zip dropped anywhere on the window opens "Add game" with it already chosen. */
export function DropFiles() {
  const { t } = useTranslation();
  const [over, setOver] = useState(false);
  useEffect(
    () =>
      desktopBridge()?.onFiles?.((now, files) => {
        setOver(now);
        if (files?.length) {
          router.navigate({ pathname: '/add', params: { dropped: JSON.stringify(files), at: String(Date.now()) } });
        }
      }),
    []
  );
  if (!over) return null;
  return (
    <View style={styles.cover}>
      <View style={styles.frame}>
        <Text style={styles.text}>{t('add.dropHere')}</Text>
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  cover: { ...StyleSheet.absoluteFill, padding: Spacing.lg, backgroundColor: 'rgba(15,10,36,0.85)', pointerEvents: 'none' },
  frame: {
    flex: 1,
    alignItems: 'center',
    justifyContent: 'center',
    borderWidth: 3,
    borderStyle: 'dashed',
    borderColor: Colors.accent,
    borderRadius: Radius.md,
  },
  text: { color: Colors.accent, fontFamily: Fonts.title, fontSize: 18, lineHeight: 30, textAlign: 'center' },
});
