// Shown by the Windows app (desktop/) and by quick previews in a browser.
import { Tabs, TabList, TabTrigger, TabSlot, type TabTriggerSlotProps } from 'expo-router/ui';
import { useTranslation } from 'react-i18next';
import type { ComponentProps } from 'react';
import { Pressable, StyleSheet, Text } from 'react-native';

import { Colors, Spacing } from '@/constants/theme';
import { useWideWindow } from '@/hooks/use-wide-window';

export default function AppTabs() {
  const { t } = useTranslation();
  const wide = useWideWindow();
  return (
    <Tabs style={{ flex: 1, flexDirection: wide ? 'row-reverse' : 'column' }}>
      <TabSlot style={{ flex: 1, backgroundColor: Colors.background }} />
      <TabList style={wide ? styles.side : styles.list}>
        <TabTrigger name="index" href="/" asChild>
          <TabButton>{t('tabs.library')}</TabButton>
        </TabTrigger>
        <TabTrigger name="add" href="/add" asChild>
          <TabButton>{t('tabs.add')}</TabButton>
        </TabTrigger>
        <TabTrigger name="settings" href="/settings" asChild>
          <TabButton>{t('tabs.settings')}</TabButton>
        </TabTrigger>
      </TabList>
    </Tabs>
  );
}

type TabButtonProps = Omit<TabTriggerSlotProps, 'ref'> & Pick<ComponentProps<typeof Pressable>, 'ref'>;

function TabButton({ children, isFocused, ...props }: TabButtonProps) {
  return (
    <Pressable {...props} style={[styles.button, isFocused && styles.focused]}>
      <Text style={[styles.label, isFocused && styles.labelFocused]}>{children}</Text>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  list: {
    flexDirection: 'row',
    justifyContent: 'space-around',
    backgroundColor: Colors.surface,
    paddingVertical: Spacing.sm,
    borderTopWidth: 1,
    borderTopColor: Colors.border,
  },
  side: {
    flexDirection: 'column',
    justifyContent: 'flex-start',
    gap: Spacing.sm,
    width: 180,
    padding: Spacing.md,
    paddingTop: Spacing.lg,
    backgroundColor: Colors.surface,
    borderRightWidth: 1,
    borderRightColor: Colors.border,
  },
  button: { paddingVertical: Spacing.sm, paddingHorizontal: Spacing.md, borderRadius: 999 },
  focused: { backgroundColor: Colors.surfaceRaised },
  label: { color: Colors.textMuted, fontWeight: '600' },
  labelFocused: { color: Colors.text },
});
