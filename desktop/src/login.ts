/** Waits on this PC for the answer of the sign-in page opened in the browser. */
import { createServer, type Server } from 'node:http';

const TEXT: Record<string, [string, string]> = {
  it: ['Fatto', 'Puoi chiudere questa pagina e tornare a Retrodex.'],
  en: ['Done', 'You can close this page and go back to Retrodex.'],
  es: ['Listo', 'Puedes cerrar esta página y volver a Retrodex.'],
  fr: ['C’est fait', 'Tu peux fermer cette page et revenir à Retrodex.'],
};
const WAIT_MS = 10 * 60_000;

export class Login {
  private stop: (() => void) | null = null;

  constructor(
    private openBrowser: (url: string) => Promise<void>,
    private done: () => void
  ) {}

  cancel(): void {
    this.stop?.();
  }

  /** `url` has a return address with port 0: it gets the real one. */
  start(url: string, language: string): Promise<string | null> {
    this.cancel();
    return new Promise((resolve, reject) => {
      const [title, text] = TEXT[language.slice(0, 2)] ?? TEXT.en;
      const server: Server = createServer((req, res) => {
        const at = new URL(req.url ?? '/', 'http://127.0.0.1');
        if (req.method !== 'GET' || at.pathname !== '/auth') return void res.writeHead(404).end();
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store', Connection: 'close' });
        res.end(
          `<!doctype html><meta charset="utf-8"><title>Retrodex</title><style>body{background:#0F0A24;color:#fff;font:18px system-ui;display:grid;place-content:center;min-height:90vh;text-align:center}h1{color:#7CFFC4}</style><h1>${title}</h1><p>${text}`
        );
        finish(at.href);
        this.done();
      });
      const finish = (value: string | null) => {
        clearTimeout(timer);
        this.stop = null;
        server.close();
        resolve(value);
      };
      const timer = setTimeout(() => finish(null), WAIT_MS);
      this.stop = () => finish(null);
      server.on('error', reject);
      server.listen(0, '127.0.0.1', () => {
        const port = (server.address() as { port: number }).port;
        this.openBrowser(url.replace('127.0.0.1%3A0%2F', `127.0.0.1%3A${port}%2F`)).catch((e: Error) => {
          finish(null);
          reject(e);
        });
      });
    });
  }
}
