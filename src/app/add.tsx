import { router, useFocusEffect, useLocalSearchParams } from 'expo-router';
import { useCallback, useEffect, useRef, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { ActivityIndicator, Pressable, StyleSheet, Text, View } from 'react-native';

import {
  applyPatch,
  canApplyPatches,
  canReadInstallers,
  desktopBridge,
  emulatorsAvailable,
  hackOfCode,
  importZip,
  inspectZip,
  isEngineAvailable,
  listGames,
  openArchive,
  pickZip,
  releaseZip,
  zipSource,
  type InstalledGame,
  type PickedZip,
  type ZipInfo,
} from '../../modules/retrodex-engine';

import { Button } from '@/components/button';
import { Card } from '@/components/card';
import { ProgressBar } from '@/components/progress-bar';
import { Screen } from '@/components/screen';
import { Colors, Fonts, Radius, Spacing } from '@/constants/theme';
import { forgetSpareSound } from '@/lib/spare-sound';
import { Alert } from '@/lib/alert';
import { importEnds, importStarts } from '@/lib/cut-import';
import { reportError } from '@/lib/error-report';
import { shortOfSpace } from '@/lib/free-space';

type Picked = { zip: PickedZip; info: ZipInfo | null };

/**
 * Files of a patch's Windows installer, picked alone instead of its archive.
 * The .exe of a game may be an installer that Retrodex opens (canReadInstallers).
 */
const INSTALL_FILE = /\.(bat|cmd|ps1|exe|vbs)$/i;

/**
 * Import flow (roadmap phase 4). Three ways in:
 * - game only (also a game with the patch already inside);
 * - game + translation patch, extracted on top of the game;
 * - patch only, applied to a game already in the Library.
 */
export default function AddGameScreen() {
  const { t } = useTranslation();
  const engine = isEngineAvailable();
  const patches = engine && canApplyPatches();
  // GBA / GB / DS ROMs and their hack patches (builds with the emulators).
  const roms = engine && emulatorsAvailable();

  const [game, setGame] = useState<Picked | null>(null);
  const [patch, setPatch] = useState<Picked | null>(null);
  const [target, setTarget] = useState<string | null>(null);
  // Opened from the Library's "Apply patch": the page is only about that game.
  const [forGame, setForGame] = useState(false);
  const params = useLocalSearchParams<{ target?: string; dropped?: string; at?: string }>();
  const [installed, setInstalled] = useState<InstalledGame[]>([]);
  const [busy, setBusy] = useState<{ label: string; percent: number } | null>(null);
  // Which slot's zip is being read right now (its index can take a while).
  const [checking, setChecking] = useState<'game' | 'patch' | null>(null);
  // Copy from a cloud or zip inside the zip, while checking (null: reading the index).
  const [prepare, setPrepare] = useState<{ phase: 'download' | 'unpack'; percent: number } | null>(
    null
  );

  // Copies made on the phone for the picked zips are deleted when leaving.
  const pickedRef = useRef<{ game: Picked | null; patch: Picked | null }>({ game: null, patch: null });
  useEffect(() => {
    pickedRef.current = { game, patch };
  }, [game, patch]);
  useEffect(
    () => () => {
      releaseZip(pickedRef.current.game?.zip);
      releaseZip(pickedRef.current.patch?.zip);
    },
    []
  );

  const clear = (which: 'game' | 'patch') => {
    if (which === 'game') {
      releaseZip(game?.zip);
      setGame(null);
    } else {
      releaseZip(patch?.zip);
      setPatch(null);
    }
  };

  useFocusEffect(
    useCallback(() => {
      setInstalled(listGames());
      if (params.target) {
        setGame(null);
        setTarget(params.target);
        setForGame(true);
        router.setParams({ target: undefined });
      }
    }, [params.target])
  );
  // Back here from the tabs: the page for a new game.
  useFocusEffect(useCallback(() => () => setForGame(false), []));

  /** Short title + a message in plain words; the full error goes to the log. */
  const showError = (title: string, e: unknown, picked?: PickedZip | null, gamePath?: string | null) => {
    console.warn('[Retrodex] import error', e);
    reportError('import', e, {
      step: title,
      game: game?.zip.name,
      patch: patch?.zip.name,
      // Where the files come from (phone storage, Drive, OneDrive…): the provider name only.
      source: zipSource(picked),
      gameSource: zipSource(game?.zip),
      patchSource: zipSource(patch?.zip),
      gameInner: game?.info?.inner ?? undefined,
      patchInner: patch?.info?.inner ?? undefined,
    });
    const raw = (e as Error)?.message ?? String(e);
    // App versions before 0.2.16 report a lost permission on the first read
    // as an unexpected error: the same plain message as ERR_FILE_ACCESS.
    const lostAccess = /SecurityException|Permission Denial/.test(raw);
    // Android refuses a file that is still downloading or sits in the trash
    // ("Only owner is able to interact with pending/trashed item"; up to
    // Android 10 it says "pending media" and there is no trash).
    const pending = /Only owner is able to interact with (pending|trashed)/.test(raw);
    // On a full phone not even a folder is made, and the file that goes in it is "not found".
    const full =
      /ENOSPC|No space left on device/.test(raw) ||
      (/ENOENT/.test(raw) && (shortOfSpace(0)?.free ?? Infinity) < 1024 ** 2) ||
      // Short of space, Android empties the cache, with the copy being read (up to 0.2.28).
      /\/cache\/import\/.*ENOENT/.test(raw);
    const code = full
      ? 'ERR_NO_SPACE'
      : pending
        ? 'ERR_FILE_PENDING'
        : lostAccess
          ? 'ERR_FILE_ACCESS'
          : (e as { code?: string }).code;
    const messages: Record<string, string> = {
      ERR_ZIP_INCOMPLETE: t('add.errorIncomplete'),
      ERR_ZIP_PASSWORD: t('add.errorPassword'),
      ERR_ZIP_UNSUPPORTED: t('add.errorUnsupported'),
      ERR_FILE_ACCESS: t('add.errorFileAccess'),
      ERR_FILE_PENDING: t('add.errorFilePending'),
      ERR_ARCHIVE_KEY: t('library.archiveText'),
      ERR_ARCHIVE_DAMAGED: t('library.archiveText'),
      ERR_NO_SPACE: t('library.archiveSpace'),
      ERR_NO_GAME: t('add.errorFileAccess'),
      // MEGA gives up after two minutes: a large game never arrives that way.
      ERR_CLOUD_READ: /\bmega\.privacy\./.test(raw) ? t('add.errorCloudMega') : t('add.errorCloud'),
      ERR_NOT_A_GAME: t('add.errorNotGame'),
      ERR_PATCH_INSTALLER: t('add.errorInstaller'),
      // Game.exe, taken out of a game already extracted, is no installer either.
      ERR_INSTALLER: t(
        /not made with Inno Setup/.test(raw) && !desktopBridge()
          ? 'add.errorGameExe'
          : 'add.errorGameInstaller'
      ),
      ERR_PATCH_ALREADY: t('add.errorPatchAlready'),
      ERR_PATCH_WRONG_GAME: t('add.errorPatchWrongGame'),
      ERR_PATCH_VERSION: t('add.errorPatchVersion'),
      ERR_PATCH_DATA: t('add.errorPatchData'),
      ERR_PATCH_WRITE: t('add.errorPatchWrite'),
      ERR_PATCH_IO: t('add.errorPatchWrite'),
      ERR_NOT_A_ROM: t('add.errorNotRom'),
      ERR_NOT_A_PATCH: t('add.errorNotRomPatch'),
      ERR_ROM_WRONG: t('add.errorRomWrong'),
      ERR_ROM_ENCRYPTED: t('add.errorRomEncrypted'),
      ERR_ROM_ALREADY_PATCHED: t('add.errorRomAlreadyPatched'),
      ERR_PATCH_DAMAGED: t('add.errorPatchDamaged'),
      ERR_PATCH_XDELTA: t('add.errorPatchXdelta'),
    };
    // A patch for the original ROM, put on a copy that already is that hack
    // (a "v1.0.9" zip with the 1.1.0 patch): say so, instead of a wrong ROM.
    const hack =
      code === 'ERR_ROM_WRONG' && gamePath
        ? hackOfCode(listGames().find((g) => g.path === gamePath)?.headerCode)
        : null;
    if (hack) messages.ERR_ROM_WRONG = t('add.errorRomIsHack', { name: hack });
    const message = (code && messages[code]) || ((e as Error).message ?? String(e));
    Alert.alert(title, message);
  };

  const read = async (which: 'game' | 'patch', zip: PickedZip) => {
    // A file taken out of a patch (its "INSTALLA ITALIANO.bat", an .exe)
    // instead of the patch's archive: say so before reading it.
    const setup = which === 'game' && /\.exe$/i.test(zip.name ?? '');
    if (INSTALL_FILE.test(zip.name ?? '') && !(setup && canReadInstallers())) {
      Alert.alert(
        t('add.pickedScriptTitle'),
        setup ? t('add.errorGameInstaller') : t('add.pickedScript', { name: zip.name })
      );
      releaseZip(zip);
      return;
    }
    try {
      clear(which);
      const entry: Picked = { zip, info: null };
      if (which === 'game') setGame(entry);
      else setPatch(entry);
      if (patches) {
        setChecking(which);
        const { size, ...info } = await inspectZip(zip, which, (phase, done, total) =>
          setPrepare({
            phase,
            percent: total > 0 ? Math.min(100, Math.floor((done / total) * 100)) : 0,
          })
        );
        // A ROM in the patch's box, or a ROM patch in the game's: it goes in the other one.
        const other = which === 'game' ? 'patch' : 'game';
        const moves = which === 'game' ? info.kind === 'rompatch' && !patch : info.kind === 'rom' && !game && !forGame;
        if (moves) {
          if (which === 'game') setGame(null);
          else setPatch(null);
          return await read(other, zip);
        }
        // The size of the zip really read (the one inside, or the copy), for the bar.
        const ready: Picked = { zip: { ...zip, size }, info };
        if (which === 'game') setGame(ready);
        else setPatch(ready);
      }
    } catch (e) {
      showError(t('add.readErrorTitle'), e, zip);
      // Nothing usable was read: free the slot instead of importing it blind.
      releaseZip(zip);
      if (which === 'game') setGame(null);
      else setPatch(null);
    } finally {
      setChecking(null);
      setPrepare(null);
    }
  };

  const pick = async (which: 'game' | 'patch') => {
    try {
      const zip = await pickZip();
      if (zip) await read(which, zip);
    } catch (e) {
      showError(t('add.readErrorTitle'), e);
    }
  };

  /** Files dropped on the window (Windows app): games go in box 1, anything else in box 2. */
  const receive = async (files: PickedZip[]) => {
    for (const zip of files) {
      setChecking('game');
      const { kind, size } = await inspectZip(zip).catch(() => ({ kind: 'game', size: 0 }));
      // The installer of a whole game is big, the one of a patch is not.
      const isPatch = kind === 'installer' ? size < 100e6 : ['files', 'rompatch'].includes(kind);
      await read(isPatch ? 'patch' : 'game', zip);
    }
  };
  const received = useRef('');
  useEffect(() => {
    if (!params.dropped || !params.at || received.current === params.at || busy || checking) return;
    received.current = params.at;
    void receive(JSON.parse(params.dropped) as PickedZip[]);
  });

  // Is the game a ROM? The picked one, or the Library game the patch goes on.
  const targetGame = installed.find((g) => g.path === target);
  const romGame = game
    ? game.info?.kind === 'rom'
    : !!targetGame?.system && targetGame.system !== 'rgss';
  const gameKind = game?.info?.kind;
  const patchKind = patch?.info?.kind;
  const gameProblem =
    gameKind === 'mvmz'
      ? t('add.errorMvMz')
      : gameKind === 'rompatch'
        ? t('add.errorRomPatchInGame')
        : gameKind === 'rom' && !roms
          ? t('add.errorRomNeedsUpdate')
          : gameKind === 'installer'
            ? t('add.errorGameInstaller')
            : gameKind === 'files'
              ? t(roms ? 'add.errorNotGameRom' : 'add.errorNotGame')
              : null;
  const patchProblem =
    patchKind === 'mvmz'
      ? t('add.errorMvMz')
      : patchKind === 'installer'
        ? t('add.errorInstaller')
        : patchKind === 'rom'
          ? t('add.errorRomInPatch')
          : romGame && patchKind && patchKind !== 'rompatch'
            ? t('add.errorNotRomPatch')
            : !romGame && (game || targetGame) && patchKind === 'rompatch'
              ? t('add.errorRomPatchForRpg')
              : null;
  const patchOnly = !game && !!patch;
  const canStart =
    !busy &&
    !checking &&
    !gameProblem &&
    !patchProblem &&
    (game ? true : patchOnly && !!target);

  const start = async (anyway = false) => {
    // Up to 0.2.25 a full iPhone closes the app halfway through the import.
    const space = anyway ? null : shortOfSpace((game?.info?.bytes ?? 0) + (patch?.info?.bytes ?? 0));
    if (space) {
      Alert.alert(
        t('add.spaceTitle'),
        t('add.spaceBody', { need: formatSize(space.need), free: formatSize(space.free) }),
        [
          { text: t('library.cancel'), style: 'cancel' },
          { text: t('add.spaceAnyway'), onPress: () => void start(true) },
        ]
      );
      return;
    }
    const total = (game?.zip.size ?? 0) + (patch?.zip.size ?? 0) || 1;
    const offset = game?.zip.size ?? 0;
    const percent = (done: number) => Math.min(100, Math.floor((done / total) * 100));
    let gamePath = target;
    try {
      if (game) {
        setBusy({ label: t('add.stepGame'), percent: 0 });
        await importStarts(game.zip.name, listGames().map((g) => g.path));
        gamePath = await importZip(game.zip, (done) =>
          setBusy({ label: t('add.stepGame'), percent: percent(done) })
        );
      }
      if (game && gamePath) await importEnds(gamePath);
      if (gamePath && !romGame) {
        const label = t('add.stepArchive');
        await openArchive(gamePath, (done, all) => setBusy({ label, percent: all ? Math.floor((done / all) * 100) : 0 })).catch((e) => {
          // Without a patch to put over it, the Library says why when it opens the game.
          if (patch) throw e;
        });
      }
      if (patch && gamePath) {
        setBusy({ label: t('add.stepPatch'), percent: percent(offset) });
        await importStarts(patch.zip.name, [], gamePath);
        await applyPatch(patch.zip, gamePath, (done) =>
          setBusy({ label: t('add.stepPatch'), percent: percent(offset + done) })
        );
        await importEnds(gamePath);
        forgetSpareSound(gamePath);
      }
      setBusy({ label: t('add.done'), percent: 100 });
      releaseZip(game?.zip);
      releaseZip(patch?.zip);
      setGame(null);
      setPatch(null);
      setTarget(null);
      router.navigate({ pathname: '/', params: gamePath && game ? { added: gamePath } : {} });
    } catch (e) {
      await importEnds();
      showError(t('add.importErrorTitle'), e, null, gamePath);
    } finally {
      setBusy(null);
    }
  };

  const only = forGame && !game ? targetGame : undefined;
  const footer = busy ? (
    <View style={styles.progress}>
      <Text style={styles.progressText} numberOfLines={1}>
        {busy.label} · {busy.percent}%
      </Text>
      <ProgressBar percent={busy.percent} />
      <Text style={styles.slotHint}>{t('add.keepOpen')}</Text>
    </View>
  ) : game || patch ? (
    <Button
      label={checking ? t('add.checkingButton') : patchOnly ? t('add.applyPatch') : t('add.import')}
      disabled={!canStart}
      onPress={() => void start()}
    />
  ) : null;

  return (
    <Screen title={t(only ? 'add.applyPatch' : 'add.title')} footer={footer}>
      <Text style={styles.intro}>{only ? t('add.introPatch', { title: only.title }) : t('add.intro')}</Text>

      {!only && (
        <FileSlot
          step={1}
          label={t('add.gameLabel')}
          hint={roms ? t('add.gameZipHintRom') : t('add.gameZipHint')}
          picked={game}
          problem={gameProblem}
          checking={checking === 'game'}
          prepare={checking === 'game' ? prepare : null}
          main={!patch || !installed.length}
          onChoose={engine && !busy && !checking ? () => pick('game') : undefined}
          onClear={game && !busy && !checking ? () => clear('game') : undefined}
        />
      )}

      <FileSlot
        step={only ? undefined : 2}
        label={only ? t('add.patchLabel') : `${t('add.patchLabel')} · ${t('add.optional').toLowerCase()}`}
        hint={
          !patches ? t('add.patchSoon') : roms ? t('add.patchZipHintRom') : t('add.patchZipHint')
        }
        picked={patch}
        problem={patchProblem}
        checking={checking === 'patch'}
        prepare={checking === 'patch' ? prepare : null}
        main={!!only}
        onChoose={patches && !busy && !checking ? () => pick('patch') : undefined}
        onClear={patch && !busy && !checking ? () => clear('patch') : undefined}
      />

      {patchOnly && !only && (
        <Card>
          <Text style={styles.slotLabel}>{t('add.applyToTitle')}</Text>
          {installed.length === 0 ? (
            <Text style={styles.slotHint}>{t('add.applyToEmpty')}</Text>
          ) : (
            installed.map((g) => (
              <Pressable
                key={g.path}
                accessibilityRole="radio"
                accessibilityState={{ checked: target === g.path }}
                onPress={() => setTarget(g.path)}
                style={[styles.choice, target === g.path && styles.choiceOn]}>
                <Text style={styles.choiceText} numberOfLines={1}>
                  {g.title}
                </Text>
              </Pressable>
            ))
          )}
        </Card>
      )}

      {only && !busy && (
        <Pressable accessibilityRole="button" onPress={() => setForGame(false)} style={styles.link}>
          <Text style={styles.linkText}>{t('add.newInstead')}</Text>
        </Pressable>
      )}

      <Text style={styles.notice}>{t('add.notice')}</Text>
    </Screen>
  );
}

function formatSize(bytes: number): string {
  if (bytes >= 1024 ** 3) return `${(bytes / 1024 ** 3).toFixed(1)} GB`;
  if (bytes >= 1024 ** 2) return `${Math.round(bytes / 1024 ** 2)} MB`;
  return `${Math.max(1, Math.round(bytes / 1024))} KB`;
}

function FileSlot({
  step,
  label,
  hint,
  picked,
  problem,
  checking,
  prepare,
  main,
  onChoose,
  onClear,
}: {
  /** Its number, when there are two. */
  step?: number;
  label: string;
  hint: string;
  picked: Picked | null;
  problem: string | null;
  checking: boolean;
  prepare: { phase: 'download' | 'unpack'; percent: number } | null;
  /** The first thing to do on the page. */
  main: boolean;
  onChoose?: () => void;
  onClear?: () => void;
}) {
  const { t } = useTranslation();
  const details: string[] = [];
  if (picked) {
    details.push(formatSize(picked.zip.size));
    if (picked.info?.language) details.push(t('add.language', { language: picked.info.language }));
    if (picked.info?.author) details.push(t('add.author', { author: picked.info.author }));
  }
  return (
    <Card>
      <View style={styles.slotHeader}>
        {step && (
          <View style={styles.badge}>
            <Text style={styles.badgeText}>{step}</Text>
          </View>
        )}
        <View style={{ flex: 1 }}>
          <Text style={styles.slotLabel}>{label}</Text>
          <Text style={styles.slotHint}>{hint}</Text>
        </View>
      </View>
      {picked && (
        <View style={styles.picked}>
          <Text style={styles.pickedName} numberOfLines={1}>
            {picked.zip.name}
          </Text>
          {picked.info?.inner && (
            <Text style={styles.slotHint} numberOfLines={1}>
              {t('add.innerZip', { name: picked.info.inner })}
            </Text>
          )}
          <Text style={styles.slotHint}>{details.join(' · ')}</Text>
          {checking && (
            <View style={styles.checking} accessibilityLiveRegion="polite">
              <ActivityIndicator size="small" color={Colors.accent} />
              <Text style={styles.checkingText}>
                {prepare?.phase === 'download'
                  ? t('add.checkingDownload', { percent: prepare.percent })
                  : prepare?.phase === 'unpack'
                    ? t('add.checkingUnpack', { percent: prepare.percent })
                    : t('add.checking')}
              </Text>
            </View>
          )}
          {problem && <Text style={styles.problem}>{problem}</Text>}
        </View>
      )}
      <View style={styles.row}>
        <View style={{ flex: 1 }}>
          <Button
            label={picked ? t('add.change') : t('add.choose')}
            variant={main && !picked ? 'primary' : 'secondary'}
            disabled={!onChoose}
            onPress={onChoose}
          />
        </View>
        {picked && onClear && (
          <Button label={t('add.remove')} variant="secondary" onPress={onClear} />
        )}
      </View>
    </Card>
  );
}

const styles = StyleSheet.create({
  intro: { color: Colors.textSecondary, fontSize: 16, lineHeight: 23 },
  slotHeader: { flexDirection: 'row', alignItems: 'center', gap: Spacing.md, marginBottom: Spacing.xs },
  badge: {
    width: 36,
    height: 36,
    borderRadius: Radius.sm,
    backgroundColor: Colors.silhouette,
    borderWidth: 2,
    borderColor: Colors.accent,
    alignItems: 'center',
    justifyContent: 'center',
  },
  badgeText: { color: Colors.accent, fontFamily: Fonts.title, fontSize: 14, marginLeft: 2 },
  slotLabel: { color: Colors.text, fontSize: 17, fontWeight: '700' },
  slotHint: { color: Colors.textMuted, fontSize: 14, marginTop: 2 },
  picked: {
    backgroundColor: Colors.silhouette,
    borderRadius: Radius.sm,
    padding: Spacing.sm,
    gap: 2,
  },
  pickedName: { color: Colors.text, fontSize: 15, fontWeight: '600' },
  checking: { flexDirection: 'row', alignItems: 'center', gap: Spacing.sm, marginTop: Spacing.xs },
  checkingText: { color: Colors.accent, fontSize: 14, fontWeight: '600' },
  problem: { color: '#FF8A8A', fontSize: 14, marginTop: Spacing.xs },
  row: { flexDirection: 'row', gap: Spacing.sm },
  choice: {
    paddingVertical: Spacing.sm,
    paddingHorizontal: Spacing.md,
    borderRadius: Radius.sm,
    borderWidth: 2,
    borderColor: Colors.border,
  },
  choiceOn: { borderColor: Colors.accent, backgroundColor: Colors.surfaceRaised },
  choiceText: { color: Colors.text, fontSize: 15 },
  progress: { gap: Spacing.sm },
  progressText: { color: Colors.textSecondary, fontSize: 14 },
  link: { alignItems: 'center', padding: Spacing.sm },
  linkText: { color: Colors.accent, fontSize: 15, fontWeight: '600' },
  notice: { color: Colors.textMuted, fontSize: 13, lineHeight: 19, textAlign: 'center' },
});
