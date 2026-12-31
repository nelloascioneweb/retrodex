import { LinearGradient } from 'expo-linear-gradient';
import { Animated, StyleSheet, View } from 'react-native';

import { Paper, Pic, useRoom } from './kit';
import { ease, frames, turns, useLoop, useTo } from './motion';

/** The rays of the logo, which turn slowly; `dark` behind the pretend app. */
export function Sky({ dark, w, h }: { dark: boolean; w: number; h: number }) {
  const { still } = useRoom();
  const spin = useLoop(90_000, still);
  const twinkle = useLoop(3000, still);
  const day = useTo(dark ? 0 : 1, { duration: 600, easing: ease.css, still });
  const size = 2 * Math.hypot(w / 2, h * 0.57);
  return (
    <View pointerEvents="none" style={[StyleSheet.absoluteFill, { overflow: 'hidden', backgroundColor: Paper.night }]}>
      <Animated.View style={{ position: 'absolute', left: w / 2 - size / 2, top: h * 0.44 - size / 2, opacity: day.interpolate({ inputRange: [0, 1], outputRange: [0.16, 1] }), transform: [{ rotate: turns(spin, [[0, 0, ease.linear], [1, 360]]) }] }}>
        <Pic name="rays" h={size} />
      </Animated.View>
      <LinearGradient colors={['rgba(15,10,36,0.45)', 'rgba(15,10,36,0)', 'rgba(22,11,58,0)', 'rgba(22,11,58,0.85)']} locations={[0, 0.3, 0.62, 1]} style={StyleSheet.absoluteFill} />
      {Array.from({ length: 14 }, (_, n) => (
        <Animated.View key={n} style={{ position: 'absolute', left: `${(n * 37 + 5) % 97}%`, top: `${(n * 23 + 4) % 58}%`, width: 4, height: 4, backgroundColor: '#C4B6FF', opacity: frames(twinkle, [[0, 1], [0.5, 0.1], [1, 1]], ((n * 7) % 30) / 30) }} />
      ))}
    </View>
  );
}
