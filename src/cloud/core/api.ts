import {
  CloudError,
  ExpiredError,
  OfflineError,
  type Cloud,
  type CloudRevision,
  type CloudSave,
  type Commit,
  type CommitResult,
} from './types.ts';

export type Provider = 'google' | 'apple' | 'dev';
export type Account = { token: string; provider: Provider; email: string | null };

type Fetch = (url: string, init: RequestInit) => Promise<Response>;
type Call = { method?: string; body?: unknown; text?: string; token?: string | null; ms?: number };

/** Talks to the Retrodex cloud server (cloud/server). */
export class CloudApi implements Cloud {
  readonly url: string;
  private readonly token: () => string | null;
  private readonly fetch: Fetch;

  constructor(url: string, token: () => string | null, fetcher: Fetch = (u, i) => fetch(u, i)) {
    this.url = url.replace(/\/+$/, '');
    this.token = token;
    this.fetch = fetcher;
  }

  private async send(path: string, { method = 'GET', body, text, token = this.token(), ms = 15_000 }: Call = {}) {
    const abort = new AbortController();
    const timer = setTimeout(() => abort.abort(), ms);
    try {
      const headers: Record<string, string> = {};
      if (token) headers.Authorization = `Bearer ${token}`;
      if (text !== undefined) headers['Content-Type'] = 'text/plain';
      else if (body !== undefined) headers['Content-Type'] = 'application/json';
      let res: Response;
      let content: string;
      try {
        res = await this.fetch(`${this.url}/v1/${path}`, {
          method,
          headers,
          signal: abort.signal,
          body: text ?? (body === undefined ? undefined : JSON.stringify(body)),
        });
        content = await res.text();
      } catch {
        throw new OfflineError('no answer');
      }
      if (res.status === 401) throw new ExpiredError('signed out');
      // Cloudflare answers 429 or 5xx when it is busy or the daily limit is over.
      if (res.status === 429 || res.status >= 500) throw new OfflineError(`busy ${res.status}`);
      return { status: res.status, content };
    } finally {
      clearTimeout(timer);
    }
  }

  private async json<T>(path: string, call?: Call, accept: number[] = []): Promise<{ status: number; data: T }> {
    const { status, content } = await this.send(path, call);
    let data: T & { error?: string };
    try {
      data = JSON.parse(content);
    } catch {
      // A hotel or train Wi-Fi page instead of our server.
      throw new OfflineError('not our server');
    }
    if (status >= 400 && !accept.includes(status)) throw new CloudError(status, data.error ?? 'unknown');
    return { status, data };
  }

  async providers(): Promise<Provider[]> {
    return (await this.json<{ providers: Provider[] }>('status', { token: null })).data.providers;
  }

  loginUrl(provider: Provider, challenge: string, redirect: string): string {
    const q = [
      ['provider', provider],
      ['challenge', challenge],
      ['redirect', redirect],
    ];
    return `${this.url}/auth/start?${q.map(([k, v]) => `${k}=${encodeURIComponent(v)}`).join('&')}`;
  }

  async openSession(code: string, verifier: string, device: string, platform: string): Promise<Account> {
    const body = { code, verifier, device, platform };
    return (await this.json<Account>('session', { method: 'POST', token: null, body })).data;
  }

  async signOut(): Promise<void> {
    await this.json('session', { method: 'DELETE' });
  }

  async deleteAccount(): Promise<void> {
    await this.json('me', { method: 'DELETE' });
  }

  async list(ms = 6_000): Promise<CloudSave[]> {
    return (await this.json<{ saves: CloudSave[] }>('saves', { ms })).data.saves;
  }

  async commit(slot: string, body: Commit): Promise<CommitResult> {
    const { status, data } = await this.json<{ current: CloudSave | null; missing: string[] }>(
      `saves/${encodeURIComponent(slot)}`,
      { method: 'POST', body },
      [409, 422]
    );
    if (status === 409) return { ok: false, conflict: data.current };
    if (status === 422) return { ok: false, missing: data.missing };
    return { ok: true, current: data.current! };
  }

  async put(sha: string, base64: string): Promise<void> {
    await this.json(`blobs/${sha}`, { method: 'PUT', text: base64, ms: 120_000 });
  }

  async get(sha: string): Promise<string> {
    const { status, content } = await this.send(`blobs/${sha}?as=base64`, { ms: 120_000 });
    if (status !== 200) throw new CloudError(status, 'file');
    return content;
  }

  async versions(slot: string): Promise<CloudRevision[]> {
    return (await this.json<{ versions: CloudRevision[] }>(`saves/${encodeURIComponent(slot)}/versions`)).data.versions;
  }

  async restore(slot: string, rev: number): Promise<CloudSave> {
    const body = { rev };
    return (await this.json<{ current: CloudSave }>(`saves/${encodeURIComponent(slot)}/restore`, { method: 'POST', body }))
      .data.current;
  }
}
