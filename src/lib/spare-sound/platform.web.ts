/** The spare sound bank in the Windows app: the main process does the work (desktop/src/engine.ts). */
import { desktopBridge } from '../../../modules/retrodex-engine';

export const ready = async () => (await desktopBridge()?.hasSpareSound?.()) ?? true;
export const needs = async (game: string) => (await desktopBridge()?.needsSpareSound?.(game)) ?? false;
export const get = async () => desktopBridge()?.getSpareSound?.();

/** The main process does it when it starts the game. */
export function prepare(_game: string): void {}
