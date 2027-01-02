/** The languages of the subtitles in the app for computers: the main process does the work (desktop/src/engine.ts). */
import { desktopBridge } from '../../../modules/retrodex-engine';

export const has = (pair: string): boolean => desktopBridge()?.hasSubtitleModel?.(pair) ?? false;
export const get = async (pair: string): Promise<void> => desktopBridge()?.getSubtitleModel?.(pair);
