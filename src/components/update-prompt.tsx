import { useTranslation } from 'react-i18next';
import { useEffect, type ReactNode } from 'react';
import { ScrollView, Text, useWindowDimensions, View } from 'react-native';

import { canInstallApkUpdates, desktopBridge } from '../../modules/retrodex-engine';

import { useCloud } from '@/cloud/cloud';
import { Button } from '@/components/button';
import { ConsentPrompt } from '@/components/consent-prompt';
import { NotifyBody } from '@/components/notify-prompt';
import { ProgressBar } from '@/components/progress-bar';
import { PromptFrame, promptStyles as styles } from '@/components/prompt-frame';
import { useGuideCovers } from '@/components/welcome-guide';
import {
  allowInstalls,
  dismiss,
  installApkUpdate,
  installPlayUpdate,
  isDismissed,
  restartOnUpdate,
  updateKey,
  useAppUpdates,
  useSmallUpdate,
  type ApkDownload,
  type ApkRelease,
  type PlayDownload,
  type PlayUpdate,
} from '@/lib/app-updates';
import { useConsent } from '@/lib/consent';
import { closeAsk, useNotifyAsk } from '@/lib/notifications';
import { setPopupOpen } from '@/lib/review';
import { markProblemsSeen, noteFor, useFixedProblems, type FixedProblem } from '@/lib/resolved-reports';

/**
 * One box at a time: first the question about the anonymous data (iPhone and
 * iPad), then an answer to what the player just did, then the
 * updates and the fixed problems, then our own questions.
 */
export function UpdatePrompt() {
  const box = useBox();
  const open = box !== null;
  // The battle of the Library waits (review-battle.tsx).
  useEffect(() => {
    setPopupOpen(open);
    return () => setPopupOpen(false);
  }, [open]);
  return box;
}

function useBox(): ReactNode {
  const update = useUpdatePopup();
  const ask = useNotifyAsk();
  const { dialog } = useCloud();
  const consent = useConsent();
  if (useGuideCovers() || consent === 'unknown') return null;
  if (consent === 'ask') return dialog ? null : <ConsentPrompt />;
  if (!ask || (ask.quiet && (update || dialog))) return update;
  return (
    <PromptFrame onClose={closeAsk}>
      <NotifyBody ask={ask} />
    </PromptFrame>
  );
}

/**
 * Popup shown when the app opens (or comes back) and a newer Retrodex is
 * ready: a new APK to install, or an EAS Update to apply with a restart.
 */
function useUpdatePopup(): ReactNode {
  const { apk, apkDownload, play, playDownload, elsewhere, dismissed, loaded } = useAppUpdates();
  const small = useSmallUpdate();
  const fixed = useFixedProblems();
  if (!loaded) return null;

  // A new APK wins: OTA updates for the old version stop there.
  if (apk) {
    // On a computer the download goes on while the player plays: the popup
    // can be closed, and comes back when only the restart is missing.
    const ready = apkDownload.phase === 'downloaded';
    // A computer whose antivirus stopped the installer: what to do now is shown even after "Later".
    const failed = !!desktopBridge() && apkDownload.phase === 'error';
    const key = updateKey('apk', ready ? `${apk.version}:ready` : failed ? `${apk.version}:failed` : apk.version);
    const busy = !desktopBridge() && apkDownload.phase !== 'idle' && apkDownload.phase !== 'error';
    if (isDismissed(dismissed, key) && !busy) return null;
    return (
      <PromptFrame onClose={() => !busy && dismiss(key)}>
        <ApkBody apk={apk} download={apkDownload} onLater={() => dismiss(key)} scrollNotes />
      </PromptFrame>
    );
  }

  // Play build: a new version on Google Play.
  if (play) {
    // Play downloads it in the background; Settings shows the progress.
    if (playDownload.phase === 'downloading') return null;
    // "Later" on the offer does not hide "Restart and install" once it is downloaded.
    const ready = playDownload.phase === 'downloaded';
    const key = updateKey('play', ready ? `${play.version}:ready` : play.version);
    if (isDismissed(dismissed, key)) return null;
    return (
      <PromptFrame onClose={() => dismiss(key)}>
        <PlayBody play={play} download={playDownload} onLater={() => dismiss(key)} />
      </PromptFrame>
    );
  }

  // Play build that Play does not own: a newer version exists elsewhere.
  if (elsewhere) {
    const key = updateKey('elsewhere', elsewhere.version);
    if (!isDismissed(dismissed, key)) {
      return (
        <PromptFrame onClose={() => dismiss(key)}>
          <ElsewhereBody apk={elsewhere} onLater={() => dismiss(key)} />
        </PromptFrame>
      );
    }
  }

  // A report sent by this phone was fixed. If the fix is an update still
  // being downloaded, wait for it: then the notice offers "Restart now" in
  // place of the usual "Update ready" popup.
  if (fixed.length > 0 && !small.busy) {
    const otaKey = updateKey('ota', small.id);
    const close = () => {
      // "Later" also covers the update popup, which would say the same thing.
      if (small.pending) dismiss(otaKey);
      void markProblemsSeen();
    };
    return (
      <PromptFrame onClose={close}>
        <FixedBody
          problems={fixed}
          pending={small.pending}
          onRestart={() => {
            void markProblemsSeen().finally(restartOnUpdate);
          }}
          onClose={close}
        />
      </PromptFrame>
    );
  }

  if (small.pending) {
    const key = updateKey('ota', small.id);
    if (isDismissed(dismissed, key)) return null;
    return (
      <PromptFrame onClose={() => dismiss(key)}>
        <OtaBody onLater={() => dismiss(key)} />
      </PromptFrame>
    );
  }
  return null;
}

function FixedBody(props: {
  problems: FixedProblem[];
  pending: boolean;
  onRestart: () => void;
  onClose: () => void;
}) {
  const { t, i18n } = useTranslation();
  const { height } = useWindowDimensions();
  const { problems, pending, onRestart, onClose } = props;
  const one = problems.length === 1;
  const unknownGame = t('resolved.unknownGame');
  // Who sent the reports: Retrodex by itself, the player, or both.
  const reported = problems.filter((p) => p.reported).length;
  // One row is always one kind, so "mixed" only happens with many.
  const kind = reported === 0 ? 'auto' : reported === problems.length ? 'report' : 'mixed';
  // Something may not be fixed yet: never say "fixed", the notes tell what changed.
  const news = problems.some((p) => p.partial);
  const what = one ? (problems[0].game ?? unknownGame) : t('resolved.problems', { count: problems.length });
  return (
    <>
      <Text style={styles.title}>
        {t(news ? (one ? 'resolved.newsTitleOne' : 'resolved.newsTitleMany') : one ? 'resolved.titleOne' : 'resolved.titleMany')}
      </Text>
      {news ? (
        <Text style={styles.body}>
          {t('resolved.newsBefore')}
          <Text style={styles.strong}>{what}</Text>
          {t('resolved.newsAfter')}
        </Text>
      ) : (
        <Text style={styles.body}>
          {one ? (
            <>
              {t(`resolved.${kind}OneBefore`)}
              <Text style={styles.strong}>{problems[0].game ?? unknownGame}</Text>
              {t(`resolved.${kind}OneAfter`)}
            </>
          ) : (
            <>
              {t(`resolved.${kind}ManyBefore`)}
              <Text style={styles.strong}>
                {t(kind === 'auto' ? 'resolved.errors' : 'resolved.problems', { count: problems.length })}
              </Text>
              {t(`resolved.${kind}ManyAfter`)}
            </>
          )}
        </Text>
      )}
      <View style={styles.notes}>
        <Text style={styles.notesTitle}>{t(news ? 'resolved.whatChanged' : 'resolved.whatWeFixed')}</Text>
        <ScrollView style={{ maxHeight: Math.round(height * 0.3) }} contentContainerStyle={styles.noteList}>
          {problems.map((p) => (
            <View key={p.ids.join(',')} style={styles.noteRow}>
              <View style={styles.bullet} />
              <View style={styles.fixText}>
                <Text style={styles.fixGame}>{p.game ?? unknownGame}</Text>
                <Text style={styles.fixNote}>{noteFor(p.note, i18n.language) ?? t('resolved.genericNote')}</Text>
              </View>
            </View>
          ))}
        </ScrollView>
      </View>
      <Text style={styles.hint}>{t(pending ? 'resolved.hintRestart' : 'resolved.hintActive')}</Text>
      <View style={styles.buttons}>
        {pending ? (
          <>
            <Button label={t('updates.restartNow')} onPress={onRestart} />
            <Button label={t('updates.later')} variant="secondary" onPress={onClose} />
          </>
        ) : (
          <Button label={t('resolved.backToPlaying')} onPress={onClose} />
        )}
      </View>
    </>
  );
}

function OtaBody({ onLater }: { onLater: () => void }) {
  const { t } = useTranslation();
  return (
    <>
      <Text style={styles.title}>{t('updates.otaTitle')}</Text>
      <Text style={styles.body}>{t('updates.otaBody')}</Text>
      <View style={styles.buttons}>
        <Button label={t('updates.restartNow')} onPress={restartOnUpdate} />
        <Button label={t('updates.later')} variant="secondary" onPress={onLater} />
      </View>
    </>
  );
}

/**
 * A newer version this app cannot install by itself (Play build that Play
 * does not own here): only says where to get it. Also used in Settings.
 */
export function ElsewhereBody({ apk, onLater }: { apk: ApkRelease; onLater?: () => void }) {
  const { t } = useTranslation();
  return (
    <>
      <Text style={styles.title}>{t('updates.apkTitle', { version: apk.version })}</Text>
      <Text style={styles.body}>{t('updates.elsewhereBody', { version: apk.version })}</Text>
      {onLater && (
        <View style={styles.buttons}>
          <Button label={t('updates.later')} variant="secondary" onPress={onLater} />
        </View>
      )}
    </>
  );
}

/** Content for a new version on Google Play, also used in Settings. */
export function PlayBody(props: { play: PlayUpdate; download: PlayDownload; onLater?: () => void }) {
  const { t } = useTranslation();
  const { play, download, onLater } = props;
  if (download.phase === 'downloaded') {
    return (
      <>
        <Text style={styles.title}>{t('updates.playDownloadedTitle')}</Text>
        <Text style={styles.body}>{t('updates.playDownloadedBody')}</Text>
        <View style={styles.buttons}>
          <Button label={t('updates.restartInstall')} onPress={() => void installPlayUpdate()} />
          {onLater && <Button label={t('updates.later')} variant="secondary" onPress={onLater} />}
        </View>
      </>
    );
  }
  return (
    <>
      <Text style={styles.title}>{t('updates.apkTitle', { version: play.version })}</Text>
      {download.phase === 'downloading' ? (
        <View style={styles.progress}>
          <ProgressBar percent={download.percent} />
          <Text style={styles.hint}>{t('updates.playDownloading', { percent: download.percent })}</Text>
        </View>
      ) : (
        <>
          <Text style={styles.hint}>
            {download.phase === 'error'
              ? t('updates.playError')
              : play.immediate
                ? t('updates.playHintImmediate')
                : t('updates.playHint')}
          </Text>
          <View style={styles.buttons}>
            <Button label={t('updates.playUpdate')} onPress={() => void installPlayUpdate()} />
            {onLater && <Button label={t('updates.later')} variant="secondary" onPress={onLater} />}
          </View>
        </>
      )}
    </>
  );
}

/** Content for a new APK, also used in Settings. */
export function ApkBody(props: {
  apk: ApkRelease;
  download: ApkDownload;
  onLater?: () => void;
  /** In the popup: long notes scroll, so the buttons always stay on screen. */
  scrollNotes?: boolean;
}) {
  const { t } = useTranslation();
  const { height } = useWindowDimensions();
  const { apk, download, onLater, scrollNotes } = props;
  const noteRows = apk.notes.map((n) => (
    <View key={n} style={styles.noteRow}>
      <View style={styles.bullet} />
      <Text style={styles.note}>{n}</Text>
    </View>
  ));
  const mb = Math.max(1, Math.round(apk.size / (1024 * 1024)));
  const desktop = !!desktopBridge();
  if (download.phase === 'downloaded') {
    return (
      <>
        <Text style={styles.title}>{t('updates.playDownloadedTitle')}</Text>
        <Text style={styles.body}>{t('updates.playDownloadedBody')}</Text>
        <View style={styles.buttons}>
          <Button label={t('updates.restartInstall')} onPress={() => void installApkUpdate(apk)} />
          {onLater && <Button label={t('updates.later')} variant="secondary" onPress={onLater} />}
        </View>
      </>
    );
  }
  return (
    <>
      <Text style={styles.title}>{t('updates.apkTitle', { version: apk.version })}</Text>
      {apk.notes.length > 0 && (
        <View style={styles.notes}>
          <Text style={styles.notesTitle}>{t('updates.whatsNew')}</Text>
          {scrollNotes ? (
            <ScrollView
              style={{ maxHeight: Math.round(height * 0.3) }}
              contentContainerStyle={styles.noteList}
              persistentScrollbar>
              {noteRows}
            </ScrollView>
          ) : (
            noteRows
          )}
        </View>
      )}
      {download.phase === 'downloading' ? (
        <View style={styles.progress}>
          <ProgressBar percent={download.percent} />
          <Text style={styles.hint}>{t('updates.downloading', { percent: download.percent })}</Text>
          {desktop && onLater && <Button label={t('updates.keepPlaying')} variant="secondary" onPress={onLater} />}
        </View>
      ) : download.phase === 'permission' ? (
        <>
          <Text style={styles.body}>{t('updates.permissionBody')}</Text>
          <View style={styles.buttons}>
            <Button label={t('updates.allow')} onPress={allowInstalls} />
          </View>
        </>
      ) : (
        <>
          <Text style={styles.hint}>
            {download.phase === 'error'
              ? t('updates.downloadError')
              : download.phase === 'installing'
                ? t('updates.installing')
                : canInstallApkUpdates()
                  ? t('updates.apkHint', { mb })
                  : t('updates.apkHintBrowser', { mb })}
          </Text>
          <View style={styles.buttons}>
            <Button
              label={t(
                download.phase === 'installing'
                  ? 'updates.installAgain'
                  : desktop && download.phase === 'error'
                    ? 'updates.fromBrowser'
                    : 'updates.install'
              )}
              onPress={() => void installApkUpdate(apk)}
            />
            {onLater && download.phase !== 'installing' && (
              <Button label={t('updates.later')} variant="secondary" onPress={onLater} />
            )}
          </View>
        </>
      )}
    </>
  );
}
