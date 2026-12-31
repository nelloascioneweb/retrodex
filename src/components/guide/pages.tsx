import type { ReactNode } from 'react';
import { useTranslation } from 'react-i18next';
import { Pressable, ScrollView, Text, View } from 'react-native';

import { answerInvite, useGuideInvite } from './store';
import { GuideButton, Pic, Rise, useRoom, type PictureName } from './kit';
import { CHAPTERS } from './steps';
import { useWords } from './tutorial';
import { Button } from '@/components/button';
import { Colors, Fonts, Radius, Spacing } from '@/constants/theme';

function Frame({ title, body, children, buttons }: { title: string; body: string; children: ReactNode; buttons: ReactNode }) {
  const { k } = useRoom();
  return (
    <View style={{ flex: 1, backgroundColor: Colors.background, alignItems: 'center' }}>
      <ScrollView style={{ width: '100%' }} contentContainerStyle={{ width: '100%', maxWidth: 640 * k, alignSelf: 'center', padding: 18 * k, gap: 11 * k }}>
        <Text accessibilityRole="header" maxFontSizeMultiplier={1.3} style={{ fontFamily: Fonts.story, fontSize: 34 * k, lineHeight: 36 * k, color: Colors.text, marginTop: 6 * k }}>{title}</Text>
        <Text style={{ color: Colors.textSecondary, fontSize: 16 * k, lineHeight: 22 * k }}>{body}</Text>
        {children}
      </ScrollView>
      <View style={{ width: '100%', maxWidth: 640 * k, padding: 18 * k, paddingTop: 10 * k, gap: 9 * k }}>{buttons}</View>
    </View>
  );
}

const cell = (k: number) => ({ flexDirection: 'row', alignItems: 'center', gap: 14 * k, backgroundColor: Colors.surface, borderWidth: 1, borderColor: Colors.border, borderRadius: 14 * k, paddingHorizontal: 14 * k, paddingVertical: 11 * k }) as const;

/** For who skips, or has no game yet: the three things to know. */
export function Recap({ skipped, close, resume }: { skipped: boolean; close: () => void; resume: () => void }) {
  const say = useWords();
  const { k } = useRoom();
  const lines: [PictureName, number][] = [['game', 1], ['folder', 2], ['console', 3]];
  return (
    <Frame
      title={say(skipped ? 'recapSkipped' : 'recapTitle')}
      body={say(skipped ? 'recapSkippedBody' : 'recapBody')}
      buttons={
        <>
          <GuideButton label={say('ok')} onPress={close} />
          {skipped && <GuideButton second label={say('resume')} onPress={resume} />}
        </>
      }>
      {lines.map(([pic, n], i) => (
        <Rise key={n} order={i} style={cell(k)}>
          <Pic name={pic} w={44 * k} />
          <View style={{ flex: 1 }}>
            <Text style={{ color: Colors.text, fontWeight: '700', fontSize: 17 * k }}>{say(`r${n}Title`)}</Text>
            <Text style={{ color: Colors.textSecondary, fontSize: 15 * k }}>{say(`r${n}Body`)}</Text>
          </View>
        </Rise>
      ))}
      <Text style={{ color: Colors.textSecondary, fontSize: 15 * k, lineHeight: 21 * k }}>{say('recapAgain')}</Text>
    </Frame>
  );
}

/** Settings → Guide: all of it, or one chapter. */
export function Chapters({ open, close }: { open: (chapter: number) => void; close: () => void }) {
  const say = useWords();
  const { k } = useRoom();
  return (
    <Frame title={say('chapters')} body={say('chaptersBody')} buttons={<GuideButton second label={say('close')} onPress={close} />}>
      {CHAPTERS.map((c, n) => (
        <Rise key={c} order={n / 2}>
          <Pressable accessibilityRole="button" onPress={() => open(n)} style={({ pressed }) => [cell(k), { minHeight: 48 }, pressed && { backgroundColor: Colors.surfaceRaised }]}>
            <Text maxFontSizeMultiplier={1.2} style={{ width: 22 * k, fontFamily: Fonts.title, fontSize: 12 * k, lineHeight: 18 * k, color: Colors.accent }}>{n + 1}</Text>
            <Text style={{ flex: 1, color: Colors.text, fontWeight: '600', fontSize: 16 * k }}>{say(c)}</Text>
          </Pressable>
        </Rise>
      ))}
    </Frame>
  );
}

/** In the Library of who had the app before this tutorial, until they answer. */
export function GuideInvite() {
  const { t } = useTranslation();
  if (!useGuideInvite()) return null;
  return (
    <View style={{ gap: Spacing.sm, padding: Spacing.md, borderRadius: Radius.md, backgroundColor: Colors.primaryStrong }}>
      <View style={{ flexDirection: 'row', alignItems: 'center', gap: Spacing.md }}>
        <View style={{ width: 60, height: 64, borderRadius: 10, overflow: 'hidden', backgroundColor: Colors.primary }}>
          <Pic name="host" w={76} style={{ marginLeft: -10, marginTop: -8 }} />
        </View>
        <Text style={{ flex: 1, fontFamily: Fonts.story, fontSize: 23, lineHeight: 25, color: Colors.text }}>{t('guide.invite')}</Text>
      </View>
      <View style={{ flexDirection: 'row', gap: Spacing.sm }}>
        <View style={{ flex: 1 }}><Button label={t('guide.inviteYes')} onPress={() => answerInvite(true)} /></View>
        <View style={{ flex: 1 }}><Button variant="secondary" label={t('guide.inviteNo')} onPress={() => answerInvite(false)} /></View>
      </View>
    </View>
  );
}
