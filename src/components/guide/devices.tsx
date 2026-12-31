import { useTranslation } from 'react-i18next';
import { Animated, StyleSheet, Text, View } from 'react-native';

import { Pic, Rise, useRoom } from './kit';
import { ease, frames, useLoop } from './motion';
import { Colors, Fonts } from '@/constants/theme';

/** The save goes from the phone to the computer through the cloud; the game and the patch are on both. */
export function Devices() {
  const { t } = useTranslation();
  const { w, h, k, wide, still } = useRoom();
  const v = useLoop(3600, still, 0.5);
  const phone = { w: Math.min(w * 0.27, h * 0.28), h: Math.min(w * 0.5, h * 0.52) };
  const screen = { w: Math.min(w * 0.48, h * 0.6), h: Math.min(w * 0.34, h * 0.42) };
  const phoneX = w * (wide ? 0.2 : 0.07);
  const screenX = w * (wide ? 0.82 : 0.94) - screen.w;
  const cloud = Math.min(w * 0.42, h * 0.34);
  const save = (wide ? 46 : 34) * k;
  const from = { x: phoneX + phone.w / 2, y: h * 0.88 - phone.h };
  const to = { x: screenX + screen.w / 2, y: h * 0.82 - screen.h };
  const top = { x: w / 2, y: h * 0.05 + cloud * 0.3 };
  const device = (width: number, height: number, file: number) => (
    <View style={{ width, height, borderWidth: 6 * k, borderColor: Colors.primary, borderRadius: 14 * k, backgroundColor: Colors.background, alignItems: 'center', justifyContent: 'center', gap: 6 * k, overflow: 'hidden' }}>
      <View style={{ flexDirection: 'row', gap: 5 * k }}>
        <Pic name="game" w={file} />
        <Pic name="patch" w={file} />
      </View>
      <Text maxFontSizeMultiplier={1} numberOfLines={2} style={{ fontFamily: Fonts.labelBold, fontSize: 12 * k, color: Colors.textSecondary, textAlign: 'center' }}>{t('guide.tagSame')}</Text>
    </View>
  );
  return (
    <View style={StyleSheet.absoluteFill} pointerEvents="none">
      <Animated.View style={{ position: 'absolute', left: (w - cloud) / 2, top: h * 0.05, transform: [{ translateY: frames(v, [[0, 0], [0.5, 8], [1, 0]]) }] }}>
        <Pic name="cloud" w={cloud} />
      </Animated.View>
      <Rise order={1} style={{ position: 'absolute', left: phoneX, bottom: h * 0.12 }}>
        {device(phone.w, phone.h, Math.min(30 * k, phone.w * 0.3))}
      </Rise>
      <Rise order={2} style={{ position: 'absolute', left: screenX, bottom: h * 0.18 }}>
        {device(screen.w, screen.h, Math.min(40 * k, screen.w * 0.24))}
      </Rise>
      <Animated.View
        style={{
          position: 'absolute', left: -save / 2, top: -save / 2,
          opacity: frames(v, [[0, 0], [0.12, 1], [0.88, 1], [1, 0]]),
          transform: [
            { translateX: frames(v, [[0, from.x, ease.inOut], [0.45, top.x], [0.55, top.x, ease.inOut], [1, to.x]]) },
            { translateY: frames(v, [[0, from.y, ease.inOut], [0.45, top.y], [0.55, top.y, ease.inOut], [1, to.y]]) },
          ],
        }}>
        <Pic name="save" h={save} />
      </Animated.View>
    </View>
  );
}
