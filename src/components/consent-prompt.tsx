import { useTranslation } from 'react-i18next';
import { Text, View } from 'react-native';

import { PRIVACY_URL } from '@/cloud/config';
import { Button } from '@/components/button';
import { PromptFrame, promptStyles as styles } from '@/components/prompt-frame';
import { Colors } from '@/constants/theme';
import { answerConsent } from '@/lib/consent';
import { openLink } from '@/lib/links';

/** iPhone and iPad, once, after the guide: may the anonymous data be sent? */
export function ConsentPrompt() {
  const { t } = useTranslation();
  return (
    <PromptFrame
      onClose={() => {}}
      buttons={
        <>
          <Button label={t('consent.yes')} onPress={() => void answerConsent(true)} />
          <Button label={t('consent.no')} variant="secondary" onPress={() => void answerConsent(false)} />
        </>
      }>
      <Text style={styles.title}>{t('consent.title')}</Text>
      <Text style={styles.body}>{t('consent.body')}</Text>
      <View style={styles.notes}>
        {(['errors', 'speed', 'online'] as const).map((what) => (
          <View key={what} style={styles.noteRow}>
            <View style={styles.bullet} />
            <Text style={styles.note}>{t(`consent.${what}`)}</Text>
          </View>
        ))}
      </View>
      <Text style={styles.hint}>{t('consent.hint')}</Text>
      <Text
        accessibilityRole="link"
        onPress={() => void openLink(PRIVACY_URL)}
        style={[styles.hint, { color: Colors.accent }]}>
        {t('cloud.privacy')}
      </Text>
    </PromptFrame>
  );
}
