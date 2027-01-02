import { Image } from 'expo-image';
import { LinearGradient } from 'expo-linear-gradient';
import { router, useFocusEffect, useIsFocused, useLocalSearchParams } from 'expo-router';
import { useCallback, useEffect, useRef, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { AppState, Platform, Pressable, StyleSheet, Text, View } from 'react-native';

import {
  addGameEndedListener,
  addGameOpenedListener,
  addVersionsListener,
  canApplyPatches,
  canDeleteGames,
  canSetPatchInfo,
  canManageArt,
  canManageSaves,
  canRenameGames,
  canRestoreSaves,
  canUseCheats,
  listSaveCopies,
  restoreSaveCopy,
  type SaveCopy,
  clearArt,
  canReportErrors,
  desktopBridge,
  deleteGame,
  exportSaves,
  extractArchive,
  importSaves,
  isEngineAvailable,
  handheldNeedsNewApp,
  launchGame,
  listArchives,
  inspectZip,
  releaseZip,
  listGames,
  openArchive,
  pickCover,
  patchTexts,
  pickZip,
  renameGame,
  saveErrorReport,
  setPatchInfo,
  type GameArchive,
  type InstalledGame,
  subtitlesMenuPage,
} from '../../modules/retrodex-engine';
import {
  cloudAvailable,
  deleteWarning,
  gameAdded,
  when,
  gameDeleted,
  gameEnded,
  openGameVersions,
  play as playWithCloud,
  savesChanged,
  openAccount,
  searchOutside,
  useCloud,
} from '@/cloud/cloud';
import { Button } from '@/components/button';
import { Card } from '@/components/card';
import { ActionSheet, type SheetAction } from '@/components/action-sheet';
import { Badge } from '@/components/badge';
import { Cartridge } from '@/components/cartridge';
import { CheatsPage } from '@/components/cheats-page';
import { CloudStatus, cloudStatus } from '@/components/cloud-status';
import { GameCover } from '@/components/game-cover';
import { GameStarting } from '@/components/game-starting';
import { GuideInvite } from '@/components/guide/pages';
import { ReviewBattle } from '@/components/review-battle';
import { ProgressBar } from '@/components/progress-bar';
import { Screen } from '@/components/screen';
import { TextPrompt } from '@/components/text-prompt';
import { pagesWork } from '@/lib/app-updates';
import {
  completeGameReport,
  dropGameReport,
  flushErrorReports,
  REPORT_MIN_LETTERS,
  reportProblem,
  waitingGameReports,
} from '@/lib/error-report';
import { Colors, Fonts, Radius, Spacing } from '@/constants/theme';
import {
  cartridgeCover,
  fetchMissingArt,
  heroCover,
  heroCredit,
  nextArt,
  onlineArtAvailable,
  searchArt,
} from '@/lib/cover-art';
import { useWideWindow } from '@/hooks/use-wide-window';
import { Alert } from '@/lib/alert';
import { cutGames, takeCutImport } from '@/lib/cut-import';
import { saysUnreadable, unreadableArchive } from '@/lib/game-archive';
import { findLanguages, languageOf } from '@/lib/game-language';
import {
  addPlayTime,
  closeOpenSessions,
  daysAgo,
  loadPlayHistory,
  markAdded,
  markStarted,
  playTime,
  totalPlayed,
  type PlayHistory,
} from '@/lib/play-history';
import { gamesUpright } from '@/lib/games-screen';
import { keyNames } from '@/lib/key-names';
import { lastWritten } from '@/lib/last-written';
import { findLostSave, takeLostSave } from '@/lib/lost-save';
import { askAfterGame, reportSent } from '@/lib/notifications';
import { noteTrouble, notNow, sessionOver } from '@/lib/review';
import { markInGame } from '@/lib/online-players';
import { measuresSpeed } from '@/lib/speed-report';
import { canHaveSubtitles, italianOf, pairOf, prepareSubtitles, setSubtitles, subtitlesOn } from '@/lib/subtitles';
import { fetchModels, missing, useModelsComing, weightOf } from '@/lib/subtitle-models';
import { fetchSpareSound, forgetSpareSound, prepareSpareSound, useSoundComing } from '@/lib/spare-sound';

/** When a game last started: a second tap on "Play" can come before it is on the screen. */
let launched = 0;
const markLaunched = () => { launched = Date.now(); };
const justLaunched = () => Date.now() - launched < 3000;

// Seen on iOS 18 and 26. Before 18 it was never tried: there the game is started anyway.
const refusesHandheld = () => handheldNeedsNewApp() && parseInt(String(Platform.Version), 10) >= 18;

export default function LibraryScreen() {
  const { t, i18n } = useTranslation();
  const engine = isEngineAvailable();
  const [games, setGames] = useState<InstalledGame[]>(() => (engine ? listGames() : []));
  const [archives, setArchives] = useState<GameArchive[]>([]);
  const [extracting, setExtracting] = useState<{
    path: string;
    name?: string;
    done: number;
    total: number;
  } | null>(null);
  // Null until it is read: the games show up already in their order.
  const [played, setHistory] = useState<PlayHistory | null>(null);
  const history = played ?? {};
  const cloud = useCloud();
  const wide = useWideWindow();
  const focused = useIsFocused();

  // Game currently open in the engine. The engine is another Android screen:
  // Retrodex goes to the background while it runs and comes back when the
  // player exits, which is when the session time is added.
  const session = useRef<{ path: string; start: number; left: boolean } | null>(null);

  // Windows app: said only when a game takes longer than usual to open.
  const [slowStart, setSlowStart] = useState(false);
  const slowTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const opened = useCallback(() => {
    clearTimeout(slowTimer.current);
    setSlowStart(false);
  }, []);
  useEffect(pagesWork, []);

  useEffect(() => {
    const finish = () => {
      const current = session.current;
      if (!current) return;
      session.current = null;
      void addPlayTime(current.path, current.start).then((h) => {
        setHistory(h);
        // Its cheats may have been turned on or off from the game's menu.
        setGames(listGames());
        // Not over the box of a report made in it. About versions, not after a game that only opened and closed.
        if (!waitingGameReports().length) {
          const ended = Date.now();
          const playedAWhile = ended - current.start > 60_000;
          setTimeout(() => {
            // First our questions: then the battle, when nothing else is on the screen.
            void askAfterGame(playedAWhile).then(() => {
              if (!session.current) void sessionOver(totalPlayed(h), ended - current.start);
            });
          }, 2000);
        }
        void gameEnded(current.path, Date.now() - current.start, h[current.path]?.totalMs ?? 0);
      });
    };
    const sub = AppState.addEventListener('change', (state) => {
      const current = session.current;
      if (!current) return;
      if (state === 'background') current.left = true;
      else if (state === 'active' && current.left) finish();
    });
    // iPhone and PC: the app never goes to the background, it is told instead.
    const ended = addGameEndedListener(finish);
    return () => {
      sub.remove();
      ended.remove();
    };
  }, []);

  const refresh = useCallback(() => {
    const list = engine ? listGames() : [];
    setGames(list);
    setArchives(engine ? listArchives() : []);
    void fetchSpareSound(list);
    for (const game of list) {
      const pair = subtitlesOn(game.path) ? pairOf(game) : null;
      if (pair) void fetchModels(...pair);
    }
    void findLanguages(list, () => setGames(listGames()));
    // Download covers for new games in the background, then show them.
    fetchMissingArt(list)
      .then((changed) => changed && setGames(listGames()))
      .catch(() => {});
  }, [engine]);

  const extract = async (archive: GameArchive) => {
    setExtracting({ path: archive.path, done: 0, total: 0 });
    try {
      await extractArchive(archive.path, (done, total) =>
        setExtracting({ path: archive.path, done, total })
      );
    } catch (e) {
      Alert.alert(t('library.extractError', { message: (e as Error).message }));
    } finally {
      setExtracting(null);
      refresh();
    }
  };

  useFocusEffect(refresh);

  useEffect(() => {
    const found = addVersionsListener(() => setGames(listGames()));
    return () => found.remove();
  }, []);

  // Also after a save was brought here: its game was played elsewhere.
  const dialog = cloud.dialog?.kind;
  useEffect(() => {
    if (dialog && dialog !== 'broughtIn') return;
    closing ??= closeOpenSessions(lastWritten)
      .then(async (longest) => {
        // Who always closes the app from the game sees the battle here.
        if (longest) await sessionOver(totalPlayed(await loadPlayHistory()), longest);
      })
      .catch(() => {});
    void closing.then(loadPlayHistory).then(setHistory);
  }, [dialog]);

  // Packed by its author in a way the engine cannot open: Retrodex takes the
  // files out where it knows how, then goes on with `then`; otherwise it says so.
  const opening = useRef(false);
  const openFirst = async (path: string, archive: string, then: () => void) => {
    if (opening.current) return;
    opening.current = true;
    const name = listGames().find((g) => g.path === path)?.title;
    setExtracting({ path, name, done: 0, total: 0 });
    let opened = false;
    let error: { code?: string; message?: string } = {};
    try {
      opened = await openArchive(path, (done, total) => setExtracting({ path, name, done, total }));
    } catch (e) {
      error = e as Error;
    } finally {
      opening.current = false;
      setExtracting(null);
    }
    if (opened) {
      refresh();
      then();
    } else if (error.code === 'ERR_NO_SPACE') {
      Alert.alert(t('library.archiveTitle'), t('library.archiveSpace'));
    } else {
      saveErrorReport({ kind: 'archive', message: `Unreadable archive ${archive}${error.message ? ` (${error.message})` : ''}`, game_path: path });
      void flushErrorReports();
      Alert.alert(t('library.archiveTitle'), t('library.archiveText'));
    }
  };
  const mustOpenFirst = (path: string, then: () => void): boolean => {
    const archive = unreadableArchive(path);
    if (archive) void openFirst(path, archive, then);
    return !!archive;
  };

  const sayNewApp = () => Alert.alert(t('library.newAppTitle'), t('library.newAppText'));

  const start = (game: InstalledGame): boolean => {
    if (isHandheld(game) && refusesHandheld()) {
      sayNewApp();
      return false;
    }
    if (mustOpenFirst(game.path, () => startRef.current(game))) return false;
    notNow();
    prepareSpareSound(game);
    if (!isHandheld(game) || game.system === 'gba' || game.system === 'nds') prepareSubtitles(game);
    try {
      launchGame(game.path, i18n.language, { firstTime: !history[game.path]?.totalMs, keys: desktopBridge() ? keyNames() : {}, upright: gamesUpright(), measure: measuresSpeed() });
      markLaunched();
      if (desktopBridge()) slowTimer.current = setTimeout(() => setSlowStart(true), 5000);
      markInGame();
      session.current = startSession(game.path);
      markStarted(game.path, session.current.start).then(setHistory);
      return true;
    } catch (e) {
      const { code, message } = e as Error & { code?: string };
      if (code === 'ERR_GAME_RUNNING' || /already running/.test(message)) {
        // A second tap while the game opens: it is on its way.
        if (justLaunched()) return false;
        const close = desktopBridge()?.closeGame;
        if (close) {
          Alert.alert(t('library.stillOpenTitle'), t('library.otherWindowText'), [
            { text: t('library.closeGame'), style: 'destructive', onPress: () => void close() },
            { text: t('library.cancel'), style: 'cancel' },
          ]);
        } else Alert.alert(t('library.stillOpenTitle'), t('library.stillOpenText'));
      } else if (isHandheld(game) && handheldNeedsNewApp()) {
        sayNewApp();
      } else {
        // iPhone: the reason alone, without the name of the function.
        Alert.alert(t('library.launchError', { message: message.replace(/^[^]*Caused by: /, '') }));
      }
      saveErrorReport({ kind: 'launch', message, game_path: game.path });
      void flushErrorReports();
      return false;
    }
  };

  // With an account the most recent save comes here first.
  const playNow = (game: InstalledGame) => {
    if (cloudAvailable && !(isHandheld(game) && refusesHandheld())) void playWithCloud(game, () => start(game));
    else start(game);
  };

  // Asked before anything else: the next save of the game would write over it.
  const lostAsked = useRef(new Set<string>());
  const play = async (game: InstalledGame) => {
    notNow();
    const cut = (await cutGames())[game.path];
    if (cut) {
      return Alert.alert(t('library.cutTitle'), t('library.cutText', { name: cut }), [
        { text: t('library.cancel'), style: 'cancel' },
        { text: t('library.cutOpen'), onPress: () => void playWhole(game) },
        { text: t('library.cutAdd'), onPress: () => router.navigate('/add') },
      ]);
    }
    return playWhole(game);
  };
  const playWhole = async (game: InstalledGame) => {
    const lost =
      isHandheld(game) && !lostAsked.current.has(game.path)
        ? await findLostSave(game.path).catch((e) => {
            console.warn('[Retrodex] lost save', e);
            return null;
          })
        : null;
    if (!lost) return playNow(game);
    if (lostAsked.current.has(game.path)) return;
    lostAsked.current.add(game.path);
    const later = () => void lostAsked.current.delete(game.path);
    Alert.alert(
      t('library.lostTitle'),
      t('library.lostText', { when: when(lost.savedAt) }),
      [
        { text: t('library.cancel'), style: 'cancel', onPress: later },
        { text: t('library.lostNo'), onPress: () => playNow(game) },
        {
          text: t('library.lostYes'),
          onPress: async () => {
            try {
              await takeLostSave(game.path, lost);
              await savesChanged(game);
              playNow(game);
            } catch (e) {
              later();
              Alert.alert(t('library.savesError', { message: (e as Error).message }));
            }
          },
        },
      ],
      { cancelable: true, onDismiss: later }
    );
  };

  // The app was closed in the middle of an import: said when it opens again.
  useEffect(() => {
    if (!engine) return;
    void takeCutImport(listGames().map((g) => g.path)).then((cut) => {
      if (!cut) return;
      Alert.alert(t('library.cutTitle'), t('library.cutText', { name: cut.name }), [
        { text: t('library.cancel'), style: 'cancel' },
        { text: t('library.cutAdd'), onPress: () => router.navigate('/add') },
      ]);
    });
    // Once, when the app opens.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Just added: its save may be waiting in the cloud.
  const { added } = useLocalSearchParams<{ added?: string }>();
  const startRef = useRef(start);
  const mustOpenFirstRef = useRef(mustOpenFirst);
  const openFirstRef = useRef(openFirst);
  useEffect(() => {
    startRef.current = start;
    mustOpenFirstRef.current = mustOpenFirst;
    openFirstRef.current = openFirst;
  });
  useEffect(() => {
    const open = addGameOpenedListener(opened);
    const ended = addGameEndedListener((path, reason) => {
      opened();
      if (!reason) return;
      noteTrouble();
      if (reason.includes('OpenGL')) Alert.alert(t('library.noGraphics'), t('library.noGraphicsHint'));
      else if (saysUnreadable(reason)) {
        void openFirstRef.current(path, reason, () => {
          const game = listGames().find((g) => g.path === path);
          if (game) startRef.current(game);
        });
      }
      else Alert.alert(t('library.launchError', { message: reason }));
    });
    return () => {
      open?.remove();
      ended.remove();
    };
  }, [opened, t]);
  useEffect(() => {
    if (!added) return;
    router.setParams({ added: undefined });
    markAdded(added).then(setHistory);
    const ready = () => void gameAdded(added, (g) => startRef.current(g));
    if (!mustOpenFirstRef.current(added, ready)) ready();
  }, [added]);

  // Game whose cover search dialog is open.
  const [searchFor, setSearchFor] = useState<InstalledGame | null>(null);
  const [searching, setSearching] = useState(false);

  const runSearch = async (text: string) => {
    if (!searchFor) return;
    setSearching(true);
    try {
      if (searchFor.customArt) await clearArt(searchFor.path, 'custom');
      const found = await searchArt(searchFor, text);
      setSearchFor(null);
      if (found) Alert.alert(t('library.coverFound', { name: found }));
      else Alert.alert(t('library.coverNotFound', { query: text.trim() }));
    } catch (e) {
      Alert.alert(t('library.coverError', { message: (e as Error).message }));
    } finally {
      setSearching(false);
      setGames(listGames());
    }
  };

  // Game being renamed.
  const [renameFor, setRenameFor] = useState<InstalledGame | null>(null);
  const [cheatsFor, setCheatsFor] = useState<InstalledGame | null>(null);

  const runRename = async (text: string) => {
    const game = renameFor;
    if (!game) return;
    setRenameFor(null);
    try {
      await renameGame(game.path, text.trim());
    } catch (e) {
      Alert.alert(t('library.renameError', { message: (e as Error).message }));
    }
    setGames(listGames());
  };

  // Game whose options menu is open.
  const [optionsFor, setOptionsFor] = useState<InstalledGame | null>(null);

  const showOptions = (game: InstalledGame) => {
    if (canDeleteGames()) setOptionsFor(game);
  };

  // Game the player is writing about.
  const [reportFor, setReportFor] = useState<InstalledGame | null>(null);
  const runReport = (text: string) => {
    if (reportFor) reportProblem(reportFor, text);
    setReportFor(null);
    // An iPhone shows no message while the box above is closing.
    setTimeout(() => void reportSent(), 400);
  };

  // A report made from a game's own menu: sent once the player says what happened.
  const [gameReport, setGameReport] = useState<{ id: string; title: string } | null>(null);
  const askWaiting = useCallback(() => {
    const next = waitingGameReports()[0];
    if (!next) return setGameReport(null);
    const clean = (p: string) => p.replace(/\\/g, '/').replace(/\/+$/, '');
    const game = (engine ? listGames() : []).find((g) => clean(g.path) === clean(next.gamePath));
    setGameReport({ id: next.id, title: game?.title ?? next.gamePath.split(/[\\/]/).filter(Boolean).pop() ?? '' });
  }, [engine]);
  useEffect(() => {
    // A report left from the last time (the app was closed in the game).
    const first = setTimeout(askWaiting, 1500);
    const sub = AppState.addEventListener('change', (state) => state === 'active' && askWaiting());
    const ended = addGameEndedListener(() => askWaiting());
    return () => {
      clearTimeout(first);
      sub.remove();
      ended.remove();
    };
  }, [askWaiting]);
  const sendWaiting = (text: string) => {
    if (gameReport) completeGameReport(gameReport.id, text);
    setGameReport(null);
    setTimeout(() => void reportSent(askWaiting), 400);
  };
  const dropWaiting = () => {
    if (gameReport) dropGameReport(gameReport.id);
    setGameReport(null);
    setTimeout(askWaiting, 400);
  };

  // The safety copies of a game, to choose one.
  const [copiesFor, setCopiesFor] = useState<{ game: InstalledGame; copies: SaveCopy[] } | null>(null);

  const showCopies = async (game: InstalledGame) => {
    const copies = await listSaveCopies(game.path).catch(() => []);
    if (copies.length) setCopiesFor({ game, copies });
    else Alert.alert(t('library.copiesNone'), t('library.copiesNoneText'));
  };

  const askCopy = (game: InstalledGame, copy: SaveCopy) =>
    Alert.alert(t('library.copyTitle'), t('library.copyText', { when: when(copy.savedAt) }), [
      { text: t('library.cancel'), style: 'cancel' },
      {
        text: t('library.copyGo'),
        onPress: async () => {
          try {
            await restoreSaveCopy(game.path, copy.id);
            void savesChanged(game);
            Alert.alert(t('library.copyDone'));
          } catch (e) {
            Alert.alert(t('library.savesError', { message: (e as Error).message }));
          }
        },
      },
    ]);

  /** Just turned on: what they need is downloaded now, if it is not here yet. */
  const getLanguages = (pair: [string, string]) => {
    const need = missing(...pair);
    if (!need.length) return;
    Alert.alert(t('subtitles.title'), t('subtitles.download', { size: weightOf(need) }));
    void fetchModels(...pair).then((ok) => {
      if (!ok) Alert.alert(t('subtitles.title'), t('subtitles.downloadError'));
    });
  };

  const subtitlesMenu = (game: InstalledGame): SheetAction[] => {
    const italian = isHandheld(game) && ((game.system !== 'gba' && game.system !== 'nds') || desktopBridge()) ? 'here' : italianOf(game);
    if (italian === 'here' || !canHaveSubtitles()) return [];
    if (italian === 'patch')
      return [{ label: t('subtitles.patch'), onPress: () => Alert.alert(t('subtitles.title'), t('subtitles.patchBody')) }];
    const on = subtitlesOn(game.path);
    const pair = pairOf(game);
    // On Android the same page as inside the games, with its small game to try the look on.
    if (pair && Platform.OS === 'android')
      return [
        {
          label: t('subtitles.menu', { state: t(on ? 'subtitles.on' : 'subtitles.off') }),
          onPress: () => {
            void subtitlesMenuPage(pair[0], pair[1], on).then((now) => {
              setSubtitles(game.path, now ? 'on' : 'off');
              if (now) getLanguages(pair);
            });
          },
        },
      ];
    const computer = desktopBridge();
    const look = computer?.subtitlesLook?.();
    return [
      {
        label: on ? 'Spegni i sottotitoli in italiano' : 'Accendi i sottotitoli in italiano',
        onPress: () => {
          setSubtitles(game.path, on ? 'off' : 'on');
          Alert.alert(on ? 'Sottotitoli spenti' : 'Sottotitoli accesi', on ? game.title : `${game.title}: i dialoghi in inglese avranno la traduzione automatica. ${computer ? 'Nel gioco, F10 cambia la posizione o li spegne.' : 'Aspetto e posizione si cambiano dal menu dentro il gioco.'}`);
        },
      },
      // On a phone the menu inside the game has them.
      ...(on && look
        ? ([['size', 'Grandezza dei sottotitoli', ['Piccola', 'Media', 'Grande']], ['ground', 'Sfondo dei sottotitoli', ['Leggero', 'Medio', 'Scuro']]] as const).map(([key, title, names]) => ({
            label: `${title}: ${names[look[key]]}`,
            onPress: () => {
              const next = (look[key] + 1) % names.length;
              computer?.setSubtitlesLook?.({ ...look, [key]: next });
              Alert.alert(title, `Ora: ${names[next]}`);
            },
          }))
        : []),
    ];
  };

  const optionActions = (game: InstalledGame): SheetAction[] => [
    ...subtitlesMenu(game),
    ...(canRenameGames() ? [{ label: t('library.rename'), onPress: () => setRenameFor(game) }] : []),
    ...(canUseCheats() && isHandheld(game) ? [{ label: t('cheats.menu'), onPress: () => setCheatsFor(game) }] : []),
    ...(canManageSaves()
      ? [
          { label: t('library.exportSaves'), onPress: () => saveExport(game) },
          { label: t('library.importSaves'), onPress: () => saveImport(game) },
          ...(canRestoreSaves() ? [{ label: t('library.copies'), onPress: () => void showCopies(game) }] : []),
          ...(desktopBridge() ? [{ label: t('library.searchSaves'), onPress: () => void searchOutside(game) }] : []),
        ]
      : []),
    ...(cloud.account
      ? [{ label: t('cloud.versionsMenu'), onPress: () => void openGameVersions(game) }]
      : []),
    ...(canApplyPatches()
      ? [
          {
            label: t('library.applyPatch'),
            onPress: () => router.navigate({ pathname: '/add', params: { target: game.path } }),
          },
        ]
      : []),
    ...(canSetPatchInfo() && !isHandheld(game)
      ? [{ label: t('library.patchIncluded'), onPress: () => markPatch(game) }]
      : []),
    ...(canManageArt()
      ? [
          { label: t('library.coverPick'), onPress: () => changeCover(game, 'pick') },
          ...(onlineArtAvailable()
            ? [
                { label: t('library.coverNext'), onPress: () => changeCover(game, 'next') },
                { label: t('library.coverSearch'), onPress: () => setSearchFor(game) },
              ]
            : []),
          ...(game.customArt
            ? [{ label: t('library.coverReset'), onPress: () => changeCover(game, 'reset') }]
            : []),
        ]
      : []),
    ...(canReportErrors() ? [{ label: t('library.report'), onPress: () => setReportFor(game) }] : []),
    { label: t('library.deleteGame'), destructive: true, onPress: () => void confirmDelete(game) },
  ];

  // The game already contains the patch: read language and author from the
  // patch zip, without copying its files (they could undo fixes in the game).
  const markPatch = async (game: InstalledGame) => {
    try {
      const zip = await pickZip();
      if (!zip) return;
      let info;
      let texts;
      try {
        info = await inspectZip(zip, 'patch');
        texts = await patchTexts(zip);
      } finally {
        releaseZip(zip);
      }
      await setPatchInfo(game.path, zip.name, info.language ?? null, info.author ?? null, texts);
      setGames(listGames());
      Alert.alert(
        t('library.patchIncludedDone'),
        [info.language, info.author && t('library.patchBy', { author: info.author })]
          .filter(Boolean)
          .join(' · ') || undefined
      );
    } catch (e) {
      Alert.alert(t('library.patchIncludedError', { message: (e as Error).message }));
    }
  };

  const changeCover = async (game: InstalledGame, how: 'pick' | 'next' | 'reset') => {
    try {
      if (how === 'pick') await pickCover(game.path);
      else if (how === 'reset') await clearArt(game.path, 'custom');
      else {
        // The online cover only shows if the user has not chosen their own.
        if (game.customArt) await clearArt(game.path, 'custom');
        if (!(await nextArt(game))) Alert.alert(t('library.coverNone'));
      }
    } catch (e) {
      Alert.alert(t('library.coverError', { message: (e as Error).message }));
    }
    setGames(listGames());
  };

  const saveExport = async (game: InstalledGame) => {
    try {
      const result = await exportSaves(game.path);
      if (!result) return;
      Alert.alert(
        result.exported.length ? t('library.exportDone') : t('library.exportNone'),
        result.exported.join('\n') || undefined
      );
    } catch (e) {
      Alert.alert(t('library.savesError', { message: (e as Error).message }));
    }
  };

  const saveImport = async (game: InstalledGame) => {
    try {
      const result = await importSaves(game.path);
      if (!result) return;
      if (result.imported.length) void savesChanged(game);
      const lines = [
        ...result.imported.map((name) => `✓ ${name}`),
        ...result.skipped.map((name) => `✗ ${name}`),
      ];
      Alert.alert(
        result.imported.length
          ? t('library.importDone', { count: result.imported.length })
          : t(
              !isHandheld(game)
                ? 'library.importNone'
                : result.skipped.some(isSaveState)
                  ? 'library.importNoneState'
                  : 'library.importNoneRom'
            ),
        [
          lines.join('\n'),
          result.imported.length ? t(isHandheld(game) ? 'library.importHintRom' : 'library.importHint') : '',
        ]
          .filter(Boolean)
          .join('\n\n')
      );
    } catch (e) {
      Alert.alert(t('library.savesError', { message: (e as Error).message }));
    }
  };

  const confirmDelete = async (game: InstalledGame) => {
    const cloudCopy = await deleteWarning(game);
    const body =
      cloudCopy === 'safe'
        ? t('cloud.deleteGameSafe')
        : cloudCopy === 'risk'
          ? t('cloud.deleteGameRisk')
          : t('library.deleteBody');
    Alert.alert(t('library.deleteTitle', { title: game.title }), body, [
      { text: t('library.cancel'), style: 'cancel' },
      {
        text: t('library.deleteGame'),
        style: 'destructive',
        onPress: async () => {
          try {
            await deleteGame(game.path);
            void gameDeleted(game.path);
            forgetSpareSound(game.path);
          } catch (e) {
            Alert.alert(t('library.deleteError', { message: (e as Error).message }));
          }
          refresh();
        },
      },
    ]);
  };

  // Most recently played or added first; the others keep alphabetical order.
  const recent = (g: InstalledGame) => Math.max(history[g.path]?.last ?? 0, history[g.path]?.added ?? 0);
  const sorted = played ? [...games].sort((a, b) => recent(b) - recent(a)) : [];
  const [featured, ...others] = sorted;
  const soundComing = useSoundComing(featured?.path);
  const modelsComing = useModelsComing(featured && subtitlesOn(featured.path) ? pairOf(featured) : null);
  // A new device: which games (and which version and patch) have a save in the
  // cloud, waiting for their file. Two playthroughs of one game are one line.
  const waiting = cloud.account
    ? [...new Map([...cloud.saves].sort((a, b) => b.savedAt - a.savedAt).map((c) => [`${c.title}\n${c.label}`, c])).entries()]
    : [];

  const lastPlayedText = (game: InstalledGame) => {
    const stats = history[game.path];
    if (!stats?.last) return t('library.neverPlayed');
    const days = daysAgo(stats.last);
    if (days <= 0) return t('library.playedToday');
    if (days === 1) return t('library.playedYesterday');
    return t('library.playedDaysAgo', { count: days });
  };

  const playTimeText = (game: InstalledGame) => {
    const time = playTime(history[game.path]?.totalMs ?? 0);
    if (!time) return null;
    return time.hours ? t('library.playTimeHours', time) : t('library.playTimeMinutes', time);
  };

  /** Said here too: a cheat left on explains a game that behaves oddly. */
  const cheatsText = (game: InstalledGame) => (game.cheatsOn ? t('cheats.onCount', { count: Number(game.cheatsOn) }) : null);

  /** "v4.1.1 · patch v1.6": tells two copies of a game apart. Not what the title says already. */
  const versionText = (game: InstalledGame) => {
    const v = (version: string) => (/^\d/.test(version) ? `v${version}` : version);
    return (
      [
        game.gameVersion && !game.title.toLowerCase().includes(game.gameVersion.toLowerCase()) && v(game.gameVersion),
        game.patchVersion && t('library.patchVersion', { version: v(game.patchVersion) }),
      ]
        .filter(Boolean)
        .join(' · ') || null
    );
  };
  /** For a screen reader. */
  const spoken = (game: InstalledGame) => [game.title, versionText(game)].filter(Boolean).join(', ');

  const heroMeta = (game: InstalledGame) =>
    [
      game.patchAuthor && t('library.patchBy', { author: game.patchAuthor }),
      lastPlayedText(game),
      playTimeText(game),
      cheatsText(game),
    ]
      .filter(Boolean)
      .join(' · ');

  return (
    <Screen
      title={t('library.title')}
      headerRight={
        games.length > 0 && (
          <Text style={styles.counter}>{t('library.gameCount', { count: games.length })}</Text>
        )
      }
      overlay={
        <ReviewBattle
          focused={focused}
          busy={
            !!(extracting || slowStart || searchFor || renameFor || reportFor || gameReport || cheatsFor || optionsFor || copiesFor)
          }
        />
      }>
      <GuideInvite />
      {featured && (
        <Pressable
          accessibilityRole="button"
          accessibilityLabel={`${t('library.continue')} ${spoken(featured)}`}
          disabled={extracting !== null}
          onPress={() => play(featured)}
          onLongPress={() => showOptions(featured)}
          style={({ pressed }) => [styles.hero, pressed && styles.heroPressed]}>
          <GameCover uri={heroCover(featured)} seed={featured.title} style={wide ? styles.heroCoverWide : styles.heroCover} />
          {!!heroCredit(featured) && (
            <Text style={styles.heroCredit} numberOfLines={1}>
              {t('library.coverCredit', { credit: heroCredit(featured) })}
            </Text>
          )}
          <LinearGradient
            pointerEvents="none"
            colors={['rgba(15,10,36,0)', 'rgba(15,10,36,0.55)', 'rgba(15,10,36,0.97)']}
            locations={[0.25, 0.55, 1]}
            style={styles.heroShade}
          />
          <View style={styles.heroText}>
            <Text style={styles.heroKicker}>
              {history[featured.path]?.last ? t('library.lastSession') : t('library.readyToPlay')}
            </Text>
            <Text style={styles.heroTitle} numberOfLines={2}>
              {featured.title}
            </Text>
            {!!versionText(featured) && (
              <Text style={styles.heroVersion} numberOfLines={1}>
                {versionText(featured)}
              </Text>
            )}
            <View style={styles.heroMetaRow}>
              <SystemBadge game={featured} />
              <LanguageBadge game={featured} />
              <Text style={styles.heroMeta} numberOfLines={2}>
                {heroMeta(featured)}
              </Text>
            </View>
            {!!cloudStatus(cloud, featured.path) && (
              <View style={styles.heroCloud}>
                <CloudStatus status={cloudStatus(cloud, featured.path)!} />
              </View>
            )}
            {soundComing && <Text style={styles.heroNote}>♪ {t('library.soundComing')}</Text>}
            {modelsComing && <Text style={styles.heroNote}>{t('subtitles.coming')}</Text>}
            <View style={styles.heroActions}>
              <View style={styles.continueButton}>
                <Text style={styles.continueLabel}>
                  ▶ {history[featured.path]?.last ? t('library.continue') : t('library.play').toUpperCase()}
                </Text>
              </View>
              {canDeleteGames() && (
                <Pressable
                  accessibilityRole="button"
                  accessibilityLabel={t('library.options')}
                  onPress={() => showOptions(featured)}
                  style={styles.moreButton}>
                  <Text style={styles.moreLabel}>⋯</Text>
                </Pressable>
              )}
            </View>
          </View>
        </Pressable>
      )}

      {others.length > 0 && <Text style={styles.section}>{t('library.otherGames')}</Text>}
      {others.length > 0 && (
        <View style={wide ? styles.othersWide : styles.others}>
          {others.map((game) => (
            <Cartridge
              key={game.path}
              title={game.title}
              version={versionText(game)}
              subtitle={cheatsText(game) ?? lastPlayedText(game)}
              playTime={playTimeText(game)}
              status={
                cloudStatus(cloud, game.path) ? <CloudStatus status={cloudStatus(cloud, game.path)!} short /> : undefined
              }
              cover={cartridgeCover(game)}
              badge={languageOf(game)}
              system={systemLabel(game)}
              playLabel={t('library.play')}
              disabled={extracting !== null}
              onPress={() => play(game)}
              onLongPress={() => showOptions(game)}
              wide={wide}
              optionsLabel={t('library.options')}
            />
          ))}
        </View>
      )}

      {archives.map((archive) => (
        <Card key={archive.path}>
          <Text style={styles.gameTitle}>{archive.name}</Text>
          <Text style={styles.gameFolder}>
            {extracting?.path === archive.path
              ? t('library.extracting', { percent: percent(extracting) })
              : t('library.archiveSize', { size: (archive.size / 1e9).toFixed(1) })}
          </Text>
          {extracting?.path === archive.path ? (
            <ProgressBar percent={percent(extracting)} />
          ) : (
            <Button
              label={t('library.extract')}
              variant="secondary"
              disabled={extracting !== null}
              onPress={() => extract(archive)}
            />
          )}
        </Card>
      ))}

      {extracting?.name && (
        <Card>
          <Text style={styles.gameTitle}>{extracting.name}</Text>
          <Text style={styles.gameFolder}>
            {t('library.extracting', { percent: percent(extracting) })}
          </Text>
          <ProgressBar percent={percent(extracting)} />
        </Card>
      )}

      {games.length === 0 && archives.length === 0 && !extracting && (
        <View style={styles.empty}>
          <Image
            source={require('@/assets/images/logo-rounded.png')}
            style={styles.logo}
            accessibilityIgnoresInvertColors
          />
          <Text style={styles.emptyTitle}>{t('library.emptyTitle')}</Text>
          <Text style={styles.emptyBody}>{t('library.emptyBody')}</Text>
          {waiting.length > 0 && (
            <View style={styles.waiting}>
              <Text style={styles.waitingTitle}>{t('library.waitingTitle')}</Text>
              {waiting.slice(0, 5).map(([key, save]) => (
                <View key={key}>
                  <Text style={styles.waitingGame} numberOfLines={1}>
                    {save.title}
                  </Text>
                  {!!save.label && (
                    <Text style={styles.waitingText} numberOfLines={1}>
                      {t('library.waitingVersion', { version: save.label })}
                    </Text>
                  )}
                </View>
              ))}
              {waiting.length > 5 && (
                <Text style={styles.waitingText}>{t('cloud.andMore', { count: waiting.length - 5 })}</Text>
              )}
              <Text style={styles.waitingText}>{t('library.waitingText')}</Text>
            </View>
          )}
          <Button label={t('library.addFirst')} onPress={() => router.navigate('/add')} />
          {cloudAvailable && !cloud.account && (
            <Pressable accessibilityRole="button" onPress={openAccount} style={styles.signIn}>
              <Text style={styles.signInLabel}>{t('library.signIn')}</Text>
            </Pressable>
          )}
        </View>
      )}

      <GameStarting visible={slowStart} />
      <TextPrompt
        key={searchFor?.path ?? 'none'}
        title={searchFor ? t('library.coverSearch') : null}
        hint={t('library.coverSearchHint')}
        initial={searchFor?.title}
        confirmLabel={t('library.coverSearchGo')}
        cancelLabel={t('library.cancel')}
        busy={searching}
        onConfirm={runSearch}
        onClose={() => setSearchFor(null)}
      />

      <TextPrompt
        key={`rename-${renameFor?.path ?? 'none'}`}
        title={renameFor ? t('library.rename') : null}
        hint={t('library.renameHint')}
        initial={renameFor?.title}
        confirmLabel={t('library.renameGo')}
        cancelLabel={t('library.cancel')}
        onConfirm={runRename}
        onClose={() => setRenameFor(null)}
      />

      <TextPrompt
        key={`report-${reportFor?.path ?? 'none'}`}
        title={reportFor ? t('library.report') : null}
        hint={t('library.reportHint')}
        long
        minLength={REPORT_MIN_LETTERS}
        confirmLabel={t('library.reportGo')}
        cancelLabel={t('library.cancel')}
        onConfirm={runReport}
        onClose={() => setReportFor(null)}
      />

      <TextPrompt
        key={`report-game-${gameReport?.id ?? 'none'}`}
        title={gameReport && !reportFor ? t('library.report') : null}
        hint={t('library.reportFromGame', { game: gameReport?.title ?? '' })}
        long
        minLength={REPORT_MIN_LETTERS}
        confirmLabel={t('library.reportGo')}
        cancelLabel={t('library.reportDrop')}
        onConfirm={sendWaiting}
        onClose={dropWaiting}
      />

      {cheatsFor && (
        <CheatsPage
          game={cheatsFor}
          onClose={() => {
            setCheatsFor(null);
            refresh();
          }}
        />
      )}

      <ActionSheet
        title={optionsFor?.title ?? null}
        actions={optionsFor ? optionActions(optionsFor) : []}
        cancelLabel={t('library.cancel')}
        onClose={() => setOptionsFor(null)}
      />
      <ActionSheet
        title={copiesFor ? t('library.copies') : null}
        note={t('library.copiesNote')}
        actions={(copiesFor?.copies ?? []).map((copy) => ({
          key: copy.id,
          label: when(copy.savedAt),
          onPress: () => copiesFor && askCopy(copiesFor.game, copy),
        }))}
        cancelLabel={t('library.cancel')}
        onClose={() => setCopiesFor(null)}
      />
    </Screen>
  );
}

/** True for GBA/GB/DS games, run by an emulator instead of RPG Maker. */
/** The quick saves of other emulators (Delta, melonDS, DeSmuME, mGBA, RetroArch, VBA). */
const isSaveState = (name: string) => /\.(svs|state\d*|state\.auto|ss\d|ds\d|ml[\dn]|st\d|dst|sgm)$/i.test(name);

function isHandheld(game: InstalledGame): boolean {
  return !!game.system && game.system !== 'rgss';
}

const SYSTEM_LABELS: Record<string, string> = { gba: 'GBA', gb: 'GB', gbc: 'GBC', nds: 'DS' };

/** Console tag: shown only once the library holds emulator games, i.e. builds that report the system. */
function systemLabel(game: InstalledGame): string | null {
  if (!game.system) return null;
  return SYSTEM_LABELS[game.system] ?? 'RPG';
}

function SystemBadge({ game }: { game: InstalledGame }) {
  const label = systemLabel(game);
  return label ? <Badge label={label} tone={label === 'RPG' ? 'muted' : 'main'} /> : null;
}

function LanguageBadge({ game }: { game: InstalledGame }) {
  const label = languageOf(game);
  return label ? <Badge label={label} /> : null;
}

/** The sessions of the last time the app was open, counted once. */
let closing: Promise<void> | undefined;

function startSession(path: string) {
  return { path, start: Date.now(), left: false };
}

/** Opacity of each band of the shade over the featured cover, top to bottom. */

function percent(p: { done: number; total: number }): number {
  return p.total > 0 ? Math.min(100, Math.floor((p.done / p.total) * 100)) : 0;
}

const styles = StyleSheet.create({
  counter: {
    color: Colors.textSecondary,
    fontFamily: Fonts.label,
    fontSize: 12,
    backgroundColor: Colors.surface,
    borderColor: Colors.border,
    borderWidth: 1,
    borderRadius: 20,
    paddingHorizontal: 10,
    paddingVertical: 4,
    overflow: 'hidden',
  },
  hero: {
    borderRadius: Radius.lg,
    overflow: 'hidden',
    borderWidth: 1,
    borderColor: Colors.border,
    backgroundColor: Colors.silhouette,
  },
  others: { gap: Spacing.md },
  othersWide: { flexDirection: 'row', flexWrap: 'wrap', gap: Spacing.md },
  heroPressed: { opacity: 0.85 },
  heroCredit: {
    position: 'absolute',
    top: Spacing.sm,
    right: Spacing.sm,
    maxWidth: '70%',
    color: 'rgba(255,255,255,0.75)',
    fontSize: 10,
    backgroundColor: 'rgba(0,0,0,0.45)',
    paddingHorizontal: 6,
    paddingVertical: 2,
    borderRadius: 4,
    overflow: 'hidden',
  },
  heroCover: { width: '100%', aspectRatio: 4 / 3 },
  heroCoverWide: { width: '100%', height: 300 },
  heroShade: { ...StyleSheet.absoluteFill },
  heroText: { position: 'absolute', left: Spacing.md, right: Spacing.md, bottom: Spacing.md },
  heroKicker: {
    alignSelf: 'flex-start',
    color: Colors.accent,
    fontFamily: Fonts.label,
    fontSize: 12,
    letterSpacing: 1,
    backgroundColor: Colors.silhouette,
    paddingHorizontal: 6,
    paddingVertical: 2,
    borderRadius: 4,
    overflow: 'hidden',
  },
  heroTitle: { color: Colors.text, fontFamily: Fonts.labelBold, fontSize: 24, lineHeight: 30, marginTop: 6 },
  heroVersion: { color: Colors.accent, fontSize: 15, fontWeight: '700', lineHeight: 20, marginTop: 2 },
  heroMetaRow: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: Spacing.sm,
    marginTop: 4,
    marginBottom: Spacing.md,
  },
  heroCloud: { flexDirection: 'row', marginTop: -Spacing.sm, marginBottom: Spacing.md },
  heroMeta: { color: Colors.textSecondary, fontSize: 13, flexShrink: 1 },
  heroNote: { color: Colors.textSecondary, fontSize: 13, marginTop: -Spacing.sm, marginBottom: Spacing.md },
  heroActions: { flexDirection: 'row', gap: Spacing.sm },
  moreButton: {
    width: 52,
    borderRadius: Radius.md,
    borderWidth: 1,
    borderColor: 'rgba(255,255,255,0.25)',
    backgroundColor: 'rgba(255,255,255,0.08)',
    alignItems: 'center',
    justifyContent: 'center',
  },
  moreLabel: { color: Colors.text, fontSize: 22, fontWeight: '700' },
  continueButton: {
    flex: 1,
    backgroundColor: Colors.accent,
    borderRadius: Radius.md,
    paddingVertical: 14,
    alignItems: 'center',
    borderBottomWidth: 4,
    borderBottomColor: Colors.accentShadow,
  },
  // Press Start 2P sits high in its line box: fixed line height, no font padding.
  continueLabel: {
    color: Colors.silhouette,
    fontFamily: Fonts.title,
    fontSize: 13,
    lineHeight: 16,
    includeFontPadding: false,
    textAlignVertical: 'center',
    paddingTop: 3,
  },
  section: {
    color: Colors.textSecondary,
    fontFamily: Fonts.labelBold,
    fontSize: 13,
    letterSpacing: 1,
    marginTop: Spacing.sm,
  },
  empty: {
    flex: 1,
    alignItems: 'center',
    justifyContent: 'center',
    gap: Spacing.md,
    paddingHorizontal: Spacing.md,
  },
  logo: { width: 132, height: 132, marginBottom: Spacing.sm },
  waiting: {
    alignSelf: 'stretch',
    maxWidth: 420,
    marginHorizontal: 'auto',
    backgroundColor: Colors.surface,
    borderRadius: Radius.md,
    padding: Spacing.md,
    gap: Spacing.xs,
  },
  waitingTitle: { color: Colors.accent, fontSize: 14, fontWeight: '700' },
  waitingGame: { color: Colors.text, fontSize: 16, fontWeight: '600' },
  waitingText: { color: Colors.textSecondary, fontSize: 14, lineHeight: 20 },
  signIn: { paddingVertical: Spacing.sm, paddingHorizontal: Spacing.md },
  signInLabel: { color: Colors.accent, fontSize: 15, fontWeight: '600', textAlign: 'center' },
  emptyTitle: { color: Colors.text, fontSize: 22, fontWeight: '700', textAlign: 'center' },
  emptyBody: {
    color: Colors.textSecondary,
    fontSize: 16,
    lineHeight: 23,
    textAlign: 'center',
    marginBottom: Spacing.sm,
  },
  gameTitle: { color: Colors.text, fontSize: 20, fontWeight: '700' },
  gameFolder: { color: Colors.textMuted, fontSize: 13 },
});
