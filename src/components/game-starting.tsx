import { useTranslation } from 'react-i18next';
import { ActivityIndicator, Modal, StyleSheet, Text, View } from 'react-native';

import { Colors, Fonts, Radius, Spacing } from '@/constants/theme';

/**
 * Windows app: the game is taking long to open. The first time an antivirus may
 * run it on its own for half a minute; without a word it looks broken.
 */
export function GameStarting({ visible }: { visible: boolean }) {
  const { t } = useTranslation();
  return (
    <Modal visible={visible} transparent animationType="fade">
      <View style={styles.overlay}>
        <View style={styles.box} role="status">
          <ActivityIndicator color={Colors.primary} size="large" />
          <Text style={styles.title}>{t('library.opening')}</Text>
          <Text style={styles.message}>{t('library.openingHint')}</Text>
        </View>
      </View>
    </Modal>
  );
}

const styles = StyleSheet.create({
  overlay: { flex: 1, justifyContent: 'center', padding: Spacing.lg, backgroundColor: 'rgba(7,5,26,0.72)' },
  box: {
    width: '100%',
    maxWidth: 460,
    alignSelf: 'center',
    backgroundColor: Colors.surface,
    borderRadius: Radius.lg,
    borderWidth: 2,
    borderColor: Colors.primary,
    padding: Spacing.lg,
    gap: Spacing.sm + 4,
  },
  title: { color: Colors.text, fontFamily: Fonts.labelBold, fontSize: 17, lineHeight: 24, textAlign: 'center' },
  message: { color: Colors.textSecondary, fontSize: 15, lineHeight: 21, textAlign: 'center' },
});
