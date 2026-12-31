import { router } from 'expo-router';
import { useEffect, useRef, useState } from 'react';
import { AccessibilityInfo, Modal, StyleSheet, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';

import { RoomProvider, type Room } from '@/components/guide/kit';
import { Chapters, Recap } from '@/components/guide/pages';
import { CHAPTERS, STEPS } from '@/components/guide/steps';
import { closeGuide, startGuide, useGuideMode, type GuideMode } from '@/components/guide/store';
import { Tutorial } from '@/components/guide/tutorial';
import { Colors } from '@/constants/theme';

export { openGuide, useGuideCovers } from '@/components/guide/store';

/**
 * The tutorial of the first start: Professor Nio and Deez explain, step by
 * step, how to get a game into Retrodex and play it, and let the player try it
 * in a pretend app. Shown once; the Settings open it again, by chapters.
 */
export function WelcomeGuide() {
  const mode = useGuideMode();
  const [still, setStill] = useState(false);
  const backRef = useRef<(() => void) | null>(null);
  useEffect(() => {
    AccessibilityInfo.isReduceMotionEnabled()
      .then(setStill)
      .catch(() => {})
      .finally(startGuide);
    const sub = AccessibilityInfo.addEventListener('reduceMotionChanged', setStill);
    return () => sub.remove();
  }, []);
  // What was open stays drawn while the window fades away.
  const [last, setLast] = useState<GuideMode>(mode);
  if (mode !== 'closed' && mode !== last) setLast(mode);
  return (
    <Modal visible={mode !== 'closed'} animationType="fade" onRequestClose={() => backRef.current?.()} statusBarTranslucent navigationBarTranslucent>
      <Guide mode={last} still={still} backRef={backRef} />
    </Modal>
  );
}

type Place = { page: 'tutorial'; at: number } | { page: 'recap'; at: number; skipped: boolean } | { page: 'chapters' };

function Guide({ mode, still, backRef }: { mode: GuideMode; still: boolean; backRef: React.RefObject<(() => void) | null> }) {
  const insets = useSafeAreaInsets();
  const [size, setSize] = useState<{ w: number; h: number } | null>(null);
  const [place, setPlace] = useState<Place>(mode === 'list' ? { page: 'chapters' } : { page: 'tutorial', at: 0 });
  const stepBack = useRef<(() => boolean) | null>(null);

  // Who skips the first time still sees the three things to know.
  const skip = (at: number) => {
    if (mode === 'first') setPlace({ page: 'recap', at, skipped: true });
    else closeGuide();
  };
  useEffect(() => {
    backRef.current = () => {
      if (place.page === 'tutorial') {
        if (!stepBack.current?.()) skip(0);
      } else closeGuide();
    };
  });

  let page: React.ReactNode = null;
  if (size) {
    const w = size.w - insets.left - insets.right;
    const h = size.h - insets.top - insets.bottom;
    // A window lying on its side has the pretend app beside its menu, like the app for computers.
    const wide = w >= 700 && w > h * 1.1;
    const k = wide ? Math.min(1.15, w / 1080, h / 680) : Math.min(w < 600 ? 1 : 1.6, w / 340, h / 690);
    const room: Room = { w, h, k, wide, still };
    page = (
      <RoomProvider value={room}>
        {place.page === 'tutorial' && (
          <Tutorial
            key={place.at} from={place.at} room={room} height={h} skip={skip} backRef={stepBack} still={still}
            end={(ready) => {
              if (!ready) return setPlace({ page: 'recap', at: STEPS.length - 1, skipped: false });
              closeGuide();
              router.navigate('/add');
            }}
          />
        )}
        {place.page === 'recap' && <Recap skipped={place.skipped} close={closeGuide} resume={() => setPlace({ page: 'tutorial', at: place.at })} />}
        {place.page === 'chapters' && (
          <Chapters open={(n) => setPlace({ page: 'tutorial', at: STEPS.findIndex((s) => s.chapter === Math.min(n, CHAPTERS.length - 1)) })} close={closeGuide} />
        )}
      </RoomProvider>
    );
  }
  return (
    <View
      style={[styles.root, { paddingTop: insets.top, paddingBottom: insets.bottom, paddingLeft: insets.left, paddingRight: insets.right }, place.page === 'tutorial' && styles.tutorial]}
      onLayout={(e) => {
        const { width: w, height: h } = e.nativeEvent.layout;
        setSize({ w, h });
      }}>
      {page && <View style={styles.page}>{page}</View>}
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: Colors.background },
  // The colours of the sky, where the edges of the screen are not used.
  tutorial: { backgroundColor: Colors.silhouette },
  page: { flex: 1, overflow: 'hidden' },
});
