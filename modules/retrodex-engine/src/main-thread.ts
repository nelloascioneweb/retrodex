/** Runs `call(path)` on the thread of the windows, where there is a way (main-thread.ios.ts). */
export function onMainThread(call: (path: string) => void, path: string): void {
  call(path);
}
