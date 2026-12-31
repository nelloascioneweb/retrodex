import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Animated, Pressable, Text, View } from 'react-native';

import { Paper, Pic, Rise, Tag, useRoom } from './kit';
import { frames, NATIVE } from './motion';
import type { Option } from './steps';
import { Colors } from '@/constants/theme';

/** The challenges of the League President: a wrong answer says why, the right one goes on. */
export function Quiz({ options, answer }: { options: Option[]; answer: (o: Option) => void }) {
  const { w, h, k, wide } = useRoom();
  const [tried, setTried] = useState<string[]>([]);
  const won = options.some((o) => !o.no && tried.includes(o.name));
  const files = !!options[0].file;
  const tall = Math.min(84 * k, (h - 60 * k) / options.length - 12 * k);
  return (
    <View
      style={{
        flex: 1, flexDirection: wide ? 'row' : 'column', alignItems: wide ? 'center' : 'stretch', justifyContent: 'center',
        gap: (wide ? 24 : 12) * k, paddingHorizontal: wide ? w * 0.06 : 20 * k, paddingTop: 8 * k, paddingBottom: 24 * k,
      }}>
      {options.map((o, i) => (
        <Rise key={o.name} order={i} style={wide ? { flex: 1 } : undefined}>
          <Card
            option={o} tall={files ? tall : undefined}
            look={tried.includes(o.name) ? (o.no ? 'no' : 'yes') : won ? 'dim' : 'plain'}
            press={() => {
              if (won) return;
              setTried([...tried, o.name]);
              answer(o);
            }}
          />
        </Rise>
      ))}
    </View>
  );
}

function Card({ option, look, press, tall }: { option: Option; look: 'plain' | 'no' | 'yes' | 'dim'; press: () => void; tall?: number }) {
  const { t } = useTranslation();
  const { k, h, wide, still } = useRoom();
  const [shake] = useState(() => new Animated.Value(0));
  const name = t(`guide.${option.name}`);
  const size = option.size ? t(`guide.${option.size}`) : option.file ? t('guide.patchSize').replace(/\d+ M/, '2 K') : '';
  return (
    <Animated.View style={{ opacity: look === 'dim' ? 0.35 : look === 'no' ? 0.75 : 1, transform: [{ translateX: frames(shake, [[0, 0], [0.33, -8], [0.66, 8], [1, 0]]) }, { scale: look === 'yes' ? 1.03 : 1 }] }}>
      <Pressable
        accessibilityRole="button"
        accessibilityLabel={`${name} ${size}`}
        testID={option.no ? 'guide-wrong' : 'guide-target'}
        onPress={() => {
          press();
          if (!option.no || still) return;
          shake.setValue(0);
          Animated.timing(shake, { toValue: 1, duration: 300, useNativeDriver: NATIVE }).start();
        }}
        style={{
          flexDirection: wide ? 'column' : 'row', alignItems: 'center', justifyContent: wide ? 'center' : 'flex-start', gap: 14 * k,
          minHeight: wide ? Math.min(230 * k, h * 0.7) : (tall ?? 84 * k), paddingHorizontal: 16 * k, paddingVertical: 10 * k,
          borderWidth: 3 * k, borderRadius: 16 * k,
          borderColor: look === 'yes' ? Colors.accent : look === 'no' ? Paper.pink : Colors.border,
          backgroundColor: look === 'yes' ? '#1D3A4A' : look === 'no' ? '#3A1F2E' : Colors.surface,
        }}>
        {option.file && <Pic name={option.file} h={wide ? 100 * k : Math.min(56 * k, (tall ?? 84 * k) * 0.68)} />}
        <View style={{ flexShrink: 1 }}>
          <Text maxFontSizeMultiplier={1.15} style={{ color: Colors.text, fontWeight: '700', fontSize: 17 * k, lineHeight: 22 * k, textAlign: wide ? 'center' : 'left' }}>{name}</Text>
          {!!size && <Text maxFontSizeMultiplier={1.15} style={{ color: Colors.textSecondary, fontSize: 14 * k, textAlign: wide ? 'center' : 'left' }}>{size}</Text>}
        </View>
      </Pressable>
      {(look === 'yes' || look === 'no') && (
        <Tag bad={look === 'no'} size={14 * k} style={{ position: 'absolute', right: 12 * k, top: -14 * k }}>
          {t(look === 'yes' ? 'guide.right' : 'guide.wrong')}
        </Tag>
      )}
    </Animated.View>
  );
}
