import { useTranslation } from 'react-i18next';
import { Text, View } from 'react-native';

import { Button } from '@/components/button';
import { answerAsk, closeAsk, type NotifyAsk } from '@/lib/notifications';

import { promptStyles as styles } from './prompt-frame';

/** After a report: thanks, and once "do you want us to let you know?". Also asked once about new versions. */
export function NotifyBody({ ask }: { ask: NotifyAsk }) {
  const { t } = useTranslation();
  const { kind, step } = ask;
  const asking = step === 'ask' || step === 'askOld';
  return (
    <>
      <Text style={styles.title}>{t(kind === 'versions' && step !== 'on' ? 'notify.versionsTitle' : 'library.reportDone')}</Text>
      <Text style={styles.body}>
        {t(
          step === 'told'
            ? 'notify.reportsTold'
            : step === 'askOld'
              ? 'notify.reportsAskOld'
              : step === 'ask'
                ? `notify.${kind}Ask`
                : step === 'on'
                  ? `notify.${kind}On`
                  : `notify.${kind}Off`,
        )}
      </Text>
      {asking && <Text style={styles.hint}>{t(`notify.${kind}Hint`)}</Text>}
      <View style={styles.buttons}>
        {asking ? (
          <>
            <Button label={t('notify.yes')} onPress={() => void answerAsk(true)} />
            <Button label={t('notify.no')} variant="secondary" onPress={() => void answerAsk(false)} />
          </>
        ) : (
          <Button label={t('notify.ok')} onPress={closeAsk} />
        )}
      </View>
    </>
  );
}
