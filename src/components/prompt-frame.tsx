import { Modal, ScrollView, StyleSheet, Text, View } from 'react-native';

import { Colors, Fonts, Spacing } from '@/constants/theme';

type Props = {
  children: React.ReactNode;
  onClose: () => void;
  /** Always in sight below the rest, which then scrolls where it does not fit. */
  buttons?: React.ReactNode;
};

/** The box of the popups of the app (updates, fixed problems, notifications). */
export function PromptFrame({ children, onClose, buttons }: Props) {
  const fits = buttons ? promptStyles.fits : null;
  return (
    <Modal visible transparent animationType="fade" onRequestClose={onClose} statusBarTranslucent>
      <View style={promptStyles.backdrop}>
        <View style={[promptStyles.frame, fits]}>
          <View style={[promptStyles.inner, fits]}>
            {(['tl', 'tr', 'bl', 'br'] as const).map((c) => (
              <View key={c} style={[promptStyles.corner, promptStyles[c]]} />
            ))}
            <Text style={promptStyles.star}>★</Text>
            {buttons ? (
              <ScrollView style={promptStyles.scroll} contentContainerStyle={promptStyles.scrolled}>
                {children}
              </ScrollView>
            ) : (
              children
            )}
            {buttons && <View style={promptStyles.buttons}>{buttons}</View>}
          </View>
        </View>
      </View>
    </Modal>
  );
}

export const promptStyles = StyleSheet.create({
  backdrop: {
    flex: 1,
    backgroundColor: 'rgba(7,5,26,0.75)',
    justifyContent: 'center',
    padding: Spacing.lg,
  },
  frame: {
    borderWidth: 3,
    borderColor: Colors.primaryStrong,
    backgroundColor: Colors.silhouette,
    padding: 3,
  },
  inner: {
    borderWidth: 2,
    borderColor: Colors.border,
    backgroundColor: Colors.surface,
    padding: Spacing.lg,
    gap: Spacing.md,
  },
  corner: { position: 'absolute', width: 6, height: 6, backgroundColor: Colors.accent },
  tl: { top: 4, left: 4 },
  tr: { top: 4, right: 4 },
  bl: { bottom: 4, left: 4 },
  br: { bottom: 4, right: 4 },
  star: { color: Colors.accent, fontFamily: Fonts.title, fontSize: 18, textAlign: 'center' },
  title: {
    color: Colors.text,
    fontFamily: Fonts.title,
    fontSize: 13,
    lineHeight: 22,
    textAlign: 'center',
    textShadowColor: Colors.primaryStrong,
    textShadowOffset: { width: 2, height: 2 },
    textShadowRadius: 0,
  },
  body: { color: Colors.textSecondary, fontSize: 15, lineHeight: 21, textAlign: 'center' },
  hint: { color: Colors.textMuted, fontSize: 13, lineHeight: 19, textAlign: 'center' },
  notes: {
    backgroundColor: Colors.silhouette,
    borderWidth: 1,
    borderColor: Colors.border,
    padding: Spacing.md,
    gap: Spacing.sm,
  },
  notesTitle: { color: Colors.accent, fontFamily: Fonts.labelBold, fontSize: 13, textTransform: 'uppercase' },
  noteList: { gap: Spacing.sm },
  noteRow: { flexDirection: 'row', gap: Spacing.sm, alignItems: 'flex-start' },
  bullet: { width: 6, height: 6, backgroundColor: Colors.primary, marginTop: 7 },
  note: { flex: 1, color: Colors.text, fontSize: 14, lineHeight: 20 },
  strong: { color: Colors.text, fontWeight: '700' },
  fixText: { flex: 1, gap: 2 },
  fixGame: { color: Colors.text, fontFamily: Fonts.labelBold, fontSize: 13 },
  fixNote: { color: Colors.textSecondary, fontSize: 14, lineHeight: 20 },
  progress: { gap: Spacing.sm },
  buttons: { gap: Spacing.sm },
  fits: { flexShrink: 1 },
  scroll: { flexGrow: 0, flexShrink: 1 },
  scrolled: { gap: Spacing.md },
});
