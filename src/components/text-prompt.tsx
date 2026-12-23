import { useState } from 'react';
import { Modal, Pressable, ScrollView, StyleSheet, Text, TextInput, View } from 'react-native';

import { Button } from '@/components/button';
import { Colors, Fonts, Radius, Spacing } from '@/constants/theme';

type Props = {
  /** Shown when not null. */
  title: string | null;
  hint?: string;
  initial?: string;
  confirmLabel: string;
  cancelLabel: string;
  busy?: boolean;
  /** A few lines of free text. */
  long?: boolean;
  /** Confirm stays off until the text has this many letters. */
  minLength?: number;
  onConfirm: (text: string) => void;
  onClose: () => void;
};

/** Small dialog with one text field (Android has no Alert.prompt). Give it a key to reset the text. */
export function TextPrompt({ title, hint, initial, confirmLabel, cancelLabel, busy, long, minLength = 1, onConfirm, onClose }: Props) {
  const [text, setText] = useState(initial ?? '');
  return (
    <Modal visible={title !== null} transparent animationType="fade" onRequestClose={onClose}>
      {/*
        The box sits in the upper part of the screen, above the keyboard, and
        never moves: when the keyboard opened or closed under a finger, the tap
        on Save was lost. "handled" keeps the keyboard from eating the tap.
      */}
      <View style={styles.fill}>
        <ScrollView contentContainerStyle={styles.center} keyboardShouldPersistTaps="handled" scrollEnabled={false}>
          <Pressable
            style={StyleSheet.absoluteFill}
            onPress={busy ? undefined : onClose}
            accessibilityLabel={cancelLabel}
          />
          <View style={styles.box}>
            <Text style={styles.title}>{title}</Text>
            {hint && <Text style={styles.hint}>{hint}</Text>}
            <TextInput
              value={text}
              onChangeText={setText}
              autoFocus
              autoCorrect={long}
              autoCapitalize={long ? 'sentences' : 'none'}
              multiline={long}
              maxLength={long ? 1000 : undefined}
              editable={!busy}
              returnKeyType={long ? undefined : 'search'}
              onSubmitEditing={long ? undefined : () => !busy && onConfirm(text)}
              style={[styles.input, long && styles.long]}
              placeholderTextColor={Colors.textMuted}
              selectionColor={Colors.accent}
            />
            <View style={styles.row}>
              <View style={styles.flex}>
                <Button label={cancelLabel} variant="secondary" disabled={busy} onPress={onClose} />
              </View>
              <View style={styles.flex}>
                <Button label={confirmLabel} disabled={busy || text.trim().length < minLength} onPress={() => onConfirm(text)} />
              </View>
            </View>
          </View>
        </ScrollView>
      </View>
    </Modal>
  );
}

const styles = StyleSheet.create({
  fill: { flex: 1 },
  center: {
    flexGrow: 1,
    justifyContent: 'flex-start',
    padding: Spacing.lg,
    paddingTop: '18%',
    backgroundColor: 'rgba(7,5,26,0.6)',
  },
  box: {
    backgroundColor: Colors.surface,
    borderRadius: Radius.lg,
    borderWidth: 2,
    borderColor: Colors.primary,
    padding: Spacing.lg,
    gap: Spacing.md,
  },
  title: { color: Colors.text, fontFamily: Fonts.labelBold, fontSize: 16 },
  hint: { color: Colors.textSecondary, fontSize: 13, lineHeight: 18 },
  input: {
    color: Colors.text,
    fontSize: 16,
    borderWidth: 1,
    borderColor: Colors.border,
    borderRadius: Radius.md,
    paddingHorizontal: Spacing.md,
    paddingVertical: 10,
    backgroundColor: Colors.background,
  },
  long: { height: 110, textAlignVertical: 'top' },
  row: { flexDirection: 'row', gap: Spacing.sm },
  flex: { flex: 1 },
});
