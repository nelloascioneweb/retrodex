import { Modal, Pressable, StyleSheet, Text, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';

import { Colors, Fonts, Radius, Spacing } from '@/constants/theme';
import { useWideWindow } from '@/hooks/use-wide-window';

export type SheetAction = { label: string; destructive?: boolean; onPress: () => void };

type Props = {
  title: string | null;
  actions: SheetAction[];
  cancelLabel: string;
  onClose: () => void;
};

/**
 * Options menu that slides up from the bottom. Used instead of Alert because
 * Android dialogs show at most three buttons.
 */
export function ActionSheet({ title, actions, cancelLabel, onClose }: Props) {
  const insets = useSafeAreaInsets();
  const wide = useWideWindow();
  return (
    <Modal visible={title !== null} transparent animationType="slide" onRequestClose={onClose}>
      <Pressable style={styles.backdrop} onPress={onClose} accessibilityLabel={cancelLabel} />
      <View style={[styles.sheet, { paddingBottom: insets.bottom + Spacing.md }, wide && styles.sheetWide]}>
        <Text style={styles.title} numberOfLines={1}>
          {title}
        </Text>
        {actions.map((action) => (
          <Pressable
            key={action.label}
            accessibilityRole="button"
            onPress={() => {
              onClose();
              action.onPress();
            }}
            style={({ pressed }) => [styles.row, pressed && styles.rowPressed]}>
            <Text style={[styles.label, action.destructive && styles.destructive]}>{action.label}</Text>
          </Pressable>
        ))}
        <Pressable
          accessibilityRole="button"
          onPress={onClose}
          style={({ pressed }) => [styles.cancel, pressed && styles.rowPressed]}>
          <Text style={styles.cancelLabel}>{cancelLabel}</Text>
        </Pressable>
      </View>
    </Modal>
  );
}

const styles = StyleSheet.create({
  backdrop: { flex: 1, backgroundColor: 'rgba(7,5,26,0.6)' },
  sheetWide: { width: '100%', maxWidth: 520, alignSelf: 'center', borderLeftWidth: 2, borderRightWidth: 2 },
  sheet: {
    backgroundColor: Colors.surface,
    borderTopLeftRadius: Radius.lg,
    borderTopRightRadius: Radius.lg,
    borderTopWidth: 2,
    borderColor: Colors.primary,
    paddingHorizontal: Spacing.md,
    paddingTop: Spacing.lg,
    gap: Spacing.sm,
  },
  title: {
    color: Colors.text,
    fontFamily: Fonts.labelBold,
    fontSize: 16,
    textAlign: 'center',
    marginBottom: Spacing.sm,
  },
  row: {
    backgroundColor: Colors.surfaceRaised,
    borderRadius: Radius.md,
    paddingVertical: Spacing.md,
    alignItems: 'center',
  },
  rowPressed: { opacity: 0.7 },
  label: { color: Colors.text, fontSize: 16, fontWeight: '600' },
  destructive: { color: '#FF7A8A' },
  cancel: { paddingVertical: Spacing.md, alignItems: 'center' },
  cancelLabel: { color: Colors.textSecondary, fontSize: 16 },
});
