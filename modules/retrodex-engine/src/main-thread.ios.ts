import { runOnUISync } from 'react-native-worklets';

/**
 * Runs `call(path)`, a function of the native module, on the main thread, and
 * waits for it. The apps for iPhone up to 0.2.25 open a GBA or DS game on the
 * thread that calls them, and iOS refuses a window made on JavaScript's: the
 * game stayed on with no screen. Later ones see to it themselves (see
 * startsOnMainThread in RetrodexEngine.ts), so this is only for those.
 */
export function onMainThread(call: (path: string) => void, path: string): void {
  const done = runOnUISync(() => {
    'worklet';
    try {
      call(path);
      return true;
    } catch {
      // What was thrown belongs to the other JavaScript: not to be looked at here.
      return false;
    }
  });
  if (!done) throw new Error('The emulator could not start');
}
