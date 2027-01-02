/** The switch of a game's subtitles in the computer's app: the main process keeps it (desktop/src/engine.ts). */
import { desktopBridge } from '../../modules/retrodex-engine';

export const canHaveSubtitles = () => !!desktopBridge()?.getSubtitles;
export const readSwitch = (path: string): string => desktopBridge()?.getSubtitles?.(path) ?? '';
export const writeSwitch = (path: string, value: string): void => desktopBridge()?.setSubtitles?.(path, value);

/** The app for computers goes from English to Italian only, for now. */
export const writePair = (_path: string, _value: string) => {};
