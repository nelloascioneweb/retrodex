import { contextBridge, ipcRenderer } from 'electron';

/** The window with the look of the subtitles (subtitles.ts): its page is assets/subs/menu.html, the same as on the iPhone. */
contextBridge.exposeInMainWorld('Android', {
  look: (on: boolean, look: string) => ipcRenderer.send('subtitles-look', on, look),
  closed: () => ipcRenderer.send('subtitles-look'),
});
