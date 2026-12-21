import { contextBridge, ipcRenderer } from 'electron';

contextBridge.exposeInMainWorld('__retrodexHost', {
  call: (name: string, args: unknown[]) => ipcRenderer.invoke('call', name, args),
  callNow: (name: string, args: unknown[]) => ipcRenderer.sendSync('callNow', name, args) as unknown,
  onEvent: (listener: (event: string, value: unknown) => void) =>
    ipcRenderer.on('event', (_e, event: string, value: unknown) => listener(event, value)),
});
