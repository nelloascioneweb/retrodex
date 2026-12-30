import { useImperativeHandle, useRef, type ComponentRef, type ReactNode, type RefObject } from 'react';
import { Image } from 'expo-image';
import { Platform, ScrollView, StyleSheet, Text, View, type ScrollViewInstance } from 'react-native';
import { SafeAreaView, type Edge } from 'react-native-safe-area-context';

import { Colors, Fonts, Spacing } from '@/constants/theme';
import { useWideWindow } from '@/hooks/use-wide-window';

type Props = {
  title: string;
  /** Shown at the right of the title, e.g. a counter. */
  headerRight?: ReactNode;
  children: ReactNode;
  /** Always in sight below the page, e.g. its main button. */
  footer?: ReactNode;
  /** Drawn over the page, still while it scrolls. */
  overlay?: ReactNode;
  /** To bring into sight what a tap unfolded at the bottom of the page. */
  handle?: RefObject<ScreenHandle | null>;
};

export type ScreenHandle = {
  /** Scrolls down as far as it takes to see the whole of this view. */
  show(view: ComponentRef<typeof View> | null): void;
};

// The tab bar of iPhone and iPad covers the end of the page.
const COVERED = Platform.OS === 'ios' ? 96 : 0;

const EDGES: Edge[] = ['top', 'left', 'right'];
// On iPhone and iPad the page goes on behind the tab bar: iOS moves the end of
// a scrolling page above it by itself, not the footer. On Android and on the
// computer the page already ends above the bar.
const FOOTER_EDGES: Edge[] = Platform.OS === 'ios' ? [...EDGES, 'bottom'] : EDGES;

/** Common page frame: safe area, dark background, big title. */
export function Screen({ title, headerRight, children, footer, overlay, handle }: Props) {
  const wide = useWideWindow();
  const scroll = useRef<ScrollViewInstance>(null);
  const offset = useRef(0);
  useImperativeHandle(handle, () => ({
    show(view) {
      const page = scroll.current;
      if (!view || !page) return;
      page.measureInWindow((_x, top, _w, height) =>
        view.measureInWindow((_vx, y, _vw, h) => {
          const hidden = y + h + Spacing.md - (top + height - COVERED);
          if (hidden > 0) scroll.current?.scrollTo({ y: offset.current + hidden, animated: true });
        }),
      );
    },
  }));
  return (
    <SafeAreaView style={styles.safeArea} edges={footer ? FOOTER_EDGES : EDGES}>
      {/* Scrolls only when the content is taller than the screen, with no bounce or glow. */}
      {/* "handled": without it, the first tap on a button of a box with a text field only closed the keyboard. */}
      <ScrollView
        ref={scroll}
        onScroll={(e) => (offset.current = e.nativeEvent.contentOffset.y)}
        scrollEventThrottle={32}
        keyboardShouldPersistTaps="handled"
        contentContainerStyle={[styles.content, wide && styles.wide]}
        bounces={false}
        overScrollMode="never"
        showsVerticalScrollIndicator={false}>
        <View style={styles.header}>
          <Image
            source={require('@/assets/images/logo-rounded.png')}
            style={styles.logo}
            accessibilityIgnoresInvertColors
          />
          <Text style={styles.title} accessibilityRole="header" numberOfLines={1}>
            {title}
          </Text>
          {headerRight && <View style={styles.right}>{headerRight}</View>}
        </View>
        <View style={styles.body}>{children}</View>
      </ScrollView>
      {footer && <View style={[styles.footer, wide && styles.wide]}>{footer}</View>}
      {overlay}
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  safeArea: { flex: 1, backgroundColor: Colors.background },
  content: { flexGrow: 1, padding: Spacing.lg },
  wide: { width: '100%', maxWidth: 960, alignSelf: 'center' },
  footer: { paddingHorizontal: Spacing.lg, paddingTop: Spacing.sm, paddingBottom: Spacing.md },
  header: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: Spacing.sm + 2,
    marginBottom: Spacing.lg,
  },
  logo: { width: 40, height: 40, borderRadius: 10 },
  // Press Start 2P sits high in its line box: fixed line height, no font padding.
  title: {
    color: Colors.text,
    fontFamily: Fonts.title,
    fontSize: 18,
    lineHeight: 22,
    includeFontPadding: false,
    paddingTop: 4,
    flexShrink: 1,
  },
  right: { marginLeft: 'auto' },
  body: { flexGrow: 1, gap: Spacing.md },
});
