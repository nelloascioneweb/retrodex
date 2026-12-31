import { useCallback, useEffect, useRef } from 'react';
import { Modal, Platform, Pressable, ScrollView, StyleSheet, Text, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';

import { Colors, Fonts, Radius, Spacing } from '@/constants/theme';
import { useWideWindow } from '@/hooks/use-wide-window';

export type SheetAction = { label: string; /** When two labels can be the same. */ key?: string; destructive?: boolean; onPress: () => void };

/** The menu takes about a third of this to go down. */
const GONE_AFTER_MS = 1500;

type Props = {
  title: string | null;
  note?: string;
  actions: SheetAction[];
  cancelLabel: string;
  onClose: () => void;
};

/**
 * Options menu that slides up from the bottom. Used instead of Alert because
 * Android dialogs show at most three buttons.
 *
 * On iPhone and iPad the choice waits until the menu is gone: a file picker
 * opened over a closing menu went away with it, without a word (30/12: "Import
 * saves" and "Export saves" did nothing in every game). On computers too: the
 * closing menu took the keys back from the box that had just opened, and what
 * was written there was lost.
 */
export function ActionSheet({ title, note, actions, cancelLabel, onClose }: Props) {
  const insets = useSafeAreaInsets();
  const wide = useWideWindow();
  const chosen = useRef<(() => void) | null>(null);
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const run = useCallback(() => {
    clearTimeout(timer.current);
    const go = chosen.current;
    chosen.current = null;
    go?.();
  }, []);
  useEffect(() => () => clearTimeout(timer.current), []);
  const choose = (action: SheetAction) => {
    // Another line tapped while the menu goes down does not count.
    if (chosen.current) return;
    onClose();
    if (Platform.OS === 'android') return action.onPress();
    chosen.current = action.onPress;
    // In case the system never says that the menu is gone.
    timer.current = setTimeout(run, GONE_AFTER_MS);
  };
  return (
    <Modal visible={title !== null} transparent animationType="slide" onRequestClose={onClose} onDismiss={run}>
      <Pressable style={styles.backdrop} onPress={onClose} accessibilityLabel={cancelLabel} />
      <View style={[styles.sheet, { paddingBottom: insets.bottom + Spacing.md }, wide && styles.sheetWide]}>
        <Text style={styles.title} numberOfLines={1}>
          {title}
        </Text>
        {!!note && <Text style={styles.note}>{note}</Text>}
        <ScrollView style={styles.list} contentContainerStyle={styles.rows} alwaysBounceVertical={false}>
          {actions.map((action) => (
            <Pressable
              key={action.key ?? action.label}
              accessibilityRole="button"
              onPress={() => choose(action)}
              style={({ pressed }) => [styles.row, pressed && styles.rowPressed]}>
              <Text style={[styles.label, action.destructive && styles.destructive]}>{action.label}</Text>
            </Pressable>
          ))}
        </ScrollView>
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
    maxHeight: '92%',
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
  note: { color: Colors.textSecondary, fontSize: 14, textAlign: 'center', marginBottom: Spacing.sm },
  list: { flexGrow: 0, flexShrink: 1 },
  rows: { gap: Spacing.sm },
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
