import { useSyncExternalStore } from 'react';
import { Modal, Pressable, ScrollView, StyleSheet, Text, View } from 'react-native';

import { Button } from '@/components/button';
import { Colors, Fonts, Radius, Spacing } from '@/constants/theme';
import { closeAlert, currentAlert, subscribeAlerts } from '@/lib/alert.web';

/** Messages and confirmations of the Windows app. */
export function AlertHost() {
  const alert = useSyncExternalStore(subscribeAlerts, currentAlert, currentAlert);
  if (!alert) return null;
  const cancel = alert.buttons.find((b) => b.style === 'cancel');
  // Esc must never answer a question that has no "cancel".
  const dismiss = () => {
    if (cancel || alert.buttons.length === 1) closeAlert(cancel ?? alert.buttons[0]);
  };
  const ordered = [...alert.buttons.filter((b) => b !== cancel), ...(cancel ? [cancel] : [])];
  return (
    <Modal visible transparent animationType="fade" onRequestClose={dismiss}>
      <ScrollView style={styles.overlay} contentContainerStyle={styles.content}>
        <View style={styles.box} role="alertdialog" aria-label={alert.title}>
          <Text style={styles.title}>{alert.title}</Text>
          {!!alert.message && <Text style={styles.message}>{alert.message}</Text>}
          {ordered.map((b, i) =>
            b.style === 'destructive' ? (
              <Pressable
                key={i}
                accessibilityRole="button"
                onPress={() => closeAlert(b)}
                style={({ pressed }) => [styles.red, pressed && styles.pressed]}>
                <Text style={styles.redText}>{b.text}</Text>
              </Pressable>
            ) : (
              <Button
                key={i}
                label={b.text ?? 'OK'}
                variant={b === cancel ? 'secondary' : undefined}
                onPress={() => closeAlert(b)}
              />
            )
          )}
        </View>
      </ScrollView>
    </Modal>
  );
}

const styles = StyleSheet.create({
  overlay: { flex: 1, backgroundColor: 'rgba(7,5,26,0.72)' },
  content: { flexGrow: 1, justifyContent: 'center', padding: Spacing.lg },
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
  title: {
    color: Colors.text,
    fontFamily: Fonts.labelBold,
    fontSize: 17,
    lineHeight: 24,
    textAlign: 'center',
  },
  message: { color: Colors.textSecondary, fontSize: 15, lineHeight: 21 },
  red: {
    backgroundColor: '#FF7A8A',
    borderRadius: Radius.md,
    paddingVertical: Spacing.md - 2,
    alignItems: 'center',
  },
  redText: {
    color: Colors.silhouette,
    fontFamily: Fonts.labelBold,
    fontSize: 16,
  },
  pressed: { opacity: 0.7 },
});
