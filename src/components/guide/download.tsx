import { useTranslation } from 'react-i18next';
import { Animated, StyleSheet, Text, View } from 'react-native';

import { FilePic, Pic, Shadow, shapeOf, Tag, useRoom } from './kit';
import { ease, frames, turns, useLoop } from './motion';
import { Colors } from '@/constants/theme';

const COLOURS = [Colors.accent, '#FFFFFF', '#FFE08A', '#C4B6FF'];

/**
 * The game falls out of Drive or MEGA, then out of a chat, and the dragon in
 * the Download folder runs to catch it. One loop, which begins again unseen.
 */
export function Download() {
  const { t } = useTranslation();
  const { w, h, wide, still, k } = useRoom();
  const v = useLoop(5600, still, 0.3);
  const L = w * (wide ? 0.33 : 0.27);
  const R = w * (wide ? 0.67 : 0.73);
  const F = wide ? Math.min(h * 0.6, w * 0.3) : Math.min(w * 0.48, h * 0.52);
  const FH = F / shapeOf('folder');
  const Z = h * 0.21;
  const D = h * 0.34;
  /** The same twice in a loop: on the left, then on the right. */
  const twice = (stops: Parameters<typeof frames>[1]) => [
    ...stops.map(([a, b, c]) => [a / 2, b, c] as const),
    ...stops.map(([a, b, c]) => [0.5 + a / 2, b, c] as const),
  ];
  const run = { transform: [{ translateX: frames(v, [[0, 0], [0.36, 0, ease.dash], [0.48, R - L], [0.86, R - L, ease.dash], [0.98, 0], [1, 0]]) }] };
  const hop = twice([[0, 0], [0.38, 0], [0.42, D * 0.09], [0.5, -D * 0.22], [0.58, 0], [0.74, 0], [0.8, -D * 0.07], [0.86, 0], [0.92, -D * 0.07], [0.98, 0]]);
  const squash = twice([[0, 1], [0.38, 1], [0.42, 0.88], [0.5, 1.06], [0.58, 1], [0.62, 0.93], [0.66, 1], [1, 1]]);
  const gulp = twice([[0, 1], [0.38, 1], [0.42, 0.8], [0.47, 1.1], [0.52, 0.97], [0.56, 1], [1, 1]]);
  const gulpX = twice([[0, 1], [0.38, 1], [0.42, 1.14], [0.47, 0.94], [0.52, 1.03], [0.56, 1], [1, 1]]);
  const got = twice([[0, 0], [0.42, 0, ease.back], [0.5, 1], [0.7, 1], [0.76, 0], [1, 0]]);
  const load = twice([[0, 0], [0.06, 0, ease.linear], [0.4, 1], [0.88, 1, ease.linear], [0.89, 0], [1, 0]]);
  const barW = F * 0.8;
  const label = (wide ? 19 : 14) * k;
  const words = { fontWeight: '700' as const, color: Colors.text, textAlign: 'center' as const, textShadowColor: Colors.silhouette, textShadowOffset: { width: 0, height: 2 }, textShadowRadius: 0 };
  return (
    <View style={StyleSheet.absoluteFill} pointerEvents="none">
      <Animated.View style={[{ position: 'absolute', left: L - F / 2, width: F, bottom: h * (wide ? 0.34 : 0.28), alignItems: 'center' }, run]}>
        <Animated.View style={{ transform: [{ translateY: frames(v, hop) }, { scaleY: frames(v, squash) }] }}>
          <Pic name="dragon" h={D} />
        </Animated.View>
      </Animated.View>

      {([L, R] as const).map((x, i) => {
        const phase = i * 0.5;
        const zw = Z * shapeOf('game');
        return (
          <Animated.View
            key={i}
            style={{
              position: 'absolute',
              left: x - zw / 2,
              top: h * 0.07,
              opacity: frames(v, [[0, 0], [0.03, 0], [0.04, 1], [0.2, 1], [0.21, 0], [1, 0]], phase),
              transform: [
                { translateY: frames(v, [[0, 0], [0.04, 0, ease.fall], [0.18, h * 0.47], [0.2, h * 0.58], [1, h * 0.58]], phase) },
                { scale: frames(v, [[0, 0.5], [0.04, 0.6, ease.fall], [0.18, 1], [0.2, 0.75], [1, 0.75]], phase) },
                { rotate: turns(v, i ? [[0, 0], [0.54, 0], [0.68, 5], [0.7, 0], [1, 0]] : [[0, 0], [0.04, 0], [0.18, 5], [0.2, 0], [1, 0]]) },
              ],
            }}>
            <View style={{ position: 'absolute', left: zw * 0.22, right: zw * 0.22, bottom: Z * 1.04, height: Z * 0.8, flexDirection: 'row', justifyContent: 'space-between', opacity: 0.45 }}>
              {[0, 1, 2].map((n) => (
                <View key={n} style={{ width: 3 * k, backgroundColor: Colors.text }} />
              ))}
            </View>
            <FilePic kind="game" label={t('guide.tagGame')} h={Z} />
          </Animated.View>
        );
      })}

      {([[L, 'cloud', 'from1'], [R, 'chat', 'from2']] as const).map(([x, pic, name], i) => (
        <View key={pic} style={{ position: 'absolute', left: x - w * 0.18, width: w * 0.36, top: h * 0.03, alignItems: 'center' }}>
          <Animated.View
            style={{
              transform: [
                { translateY: frames(v, [[0, 0], [0.07, 0], [0.2, -h * 0.01], [0.35, 0], [0.5, -h * 0.01], [0.65, 0], [0.8, -h * 0.01], [0.96, 0], [1, 0]], i * 0.5) },
                { scaleX: frames(v, [[0, 1], [0.03, 1.16], [0.05, 0.93], [0.07, 1], [1, 1]], i * 0.5) },
                { scaleY: frames(v, [[0, 1], [0.03, 0.78], [0.05, 1.14], [0.07, 1], [1, 1]], i * 0.5) },
              ],
            }}>
            <Pic name={pic} h={h * 0.19} />
          </Animated.View>
          <Text maxFontSizeMultiplier={1} style={[words, { marginTop: 5 * k, fontSize: label }]}>{t(`guide.${name}`)}</Text>
        </View>
      ))}

      <Animated.View style={[{ position: 'absolute', left: L - F / 2, width: F, height: FH, bottom: h * 0.07 }, run]}>
        <Shadow w={F} h={FH} />
        <Animated.View
          style={{ height: FH, transform: [{ translateY: frames(v, gulp.map(([a, s, e]) => [a, (FH * (1 - s)) / 2, e] as const)) }, { scaleX: frames(v, gulpX) }, { scaleY: frames(v, gulp) }] }}>
          <Pic name="folder" w={F} />
          <View style={{ position: 'absolute', left: F * 0.1, width: barW, bottom: FH * 0.14 }}>
            <Text maxFontSizeMultiplier={1} numberOfLines={1} adjustsFontSizeToFit style={[words, { fontSize: label * 0.95 }]}>{t('guide.folder')}</Text>
            <View style={{ height: 8 * k, marginTop: 4 * k, borderWidth: 2 * k, borderColor: Colors.silhouette, backgroundColor: Colors.silhouette, overflow: 'hidden' }}>
              <Animated.View style={{ height: '100%', backgroundColor: Colors.accent, transform: [{ translateX: frames(v, load.map(([a, s, e]) => [a, (s - 1) * barW, e] as const)) }] }} />
            </View>
          </View>
        </Animated.View>
        {COLOURS.concat(COLOURS).map((c, i) => {
          const a = ((i * 45 - 157) * Math.PI) / 180;
          const go = (d: number) => twice([[0, 0], [0.41, 0], [0.58, d * h * 0.26], [1, d * h * 0.26]]);
          return (
            <Animated.View
              key={i}
              style={{
                position: 'absolute', left: F / 2, top: FH * 0.1, width: 7 * k, height: 7 * k, backgroundColor: c,
                opacity: frames(v, twice([[0, 0], [0.41, 0], [0.42, 1], [0.58, 0], [1, 0]])),
                transform: [{ translateX: frames(v, go(Math.cos(a))) }, { translateY: frames(v, go(Math.sin(a))) }],
              }}
            />
          );
        })}
        <Animated.View style={{ position: 'absolute', left: -F, right: -F, top: -FH * 0.04, alignItems: 'center', transform: [{ scale: frames(v, got) }] }}>
          <Tag>{t('guide.tagGot')}</Tag>
        </Animated.View>
      </Animated.View>
    </View>
  );
}
