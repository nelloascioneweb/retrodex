import { contextBridge, ipcRenderer, webUtils } from 'electron';

contextBridge.exposeInMainWorld('__retrodexHost', {
  os: process.platform === 'darwin' ? 'mac' : 'windows',
  call: (name: string, args: unknown[]) => ipcRenderer.invoke('call', name, args),
  callNow: (name: string, args: unknown[]) => ipcRenderer.sendSync('callNow', name, args) as unknown,
  pathOf: (file: File) => webUtils.getPathForFile(file),
  onEvent: (listener: (event: string, value: unknown) => void) =>
    ipcRenderer.on('event', (_e, event: string, value: unknown) => listener(event, value)),
});
