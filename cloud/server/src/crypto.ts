/** Small helpers over WebCrypto. */
const enc = new TextEncoder();

export function b64url(bytes: ArrayBuffer | Uint8Array): string {
  const b = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  let s = '';
  for (let i = 0; i < b.length; i += 0x8000) s += String.fromCharCode(...b.subarray(i, i + 0x8000));
  return btoa(s).replaceAll('+', '-').replaceAll('/', '_').replace(/=+$/, '');
}

export function unb64(text: string): Uint8Array {
  const s = atob(text.replaceAll('-', '+').replaceAll('_', '/').replace(/\s+/g, ''));
  const out = new Uint8Array(s.length);
  for (let i = 0; i < s.length; i++) out[i] = s.charCodeAt(i);
  return out;
}

export function hex(bytes: ArrayBuffer): string {
  return [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

export function randomToken(bytes = 32): string {
  return b64url(crypto.getRandomValues(new Uint8Array(bytes)));
}

export async function sha256(data: string | Uint8Array): Promise<ArrayBuffer> {
  return crypto.subtle.digest('SHA-256', typeof data === 'string' ? enc.encode(data) : data);
}

async function hmacKey(secret: string): Promise<CryptoKey> {
  return crypto.subtle.importKey('raw', enc.encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, [
    'sign',
    'verify',
  ]);
}

export async function hmac(secret: string, text: string): Promise<string> {
  return b64url(await crypto.subtle.sign('HMAC', await hmacKey(secret), enc.encode(text)));
}

/** A value only this server can have written, readable but not changeable by others. */
export async function seal(secret: string, value: object): Promise<string> {
  const body = b64url(enc.encode(JSON.stringify(value)));
  return `${body}.${await hmac(secret, body)}`;
}

export async function unseal<T extends { exp: number }>(secret: string, text: string): Promise<T | null> {
  try {
    const [body, sig] = text.split('.');
    const ok = await crypto.subtle.verify('HMAC', await hmacKey(secret), unb64(sig), enc.encode(body));
    if (!ok) return null;
    const value = JSON.parse(new TextDecoder().decode(unb64(body))) as T;
    return value.exp > Date.now() ? value : null;
  } catch {
    return null;
  }
}

/** The claims of a JWT received straight from the provider over HTTPS. */
export function jwtClaims(token: string): Record<string, unknown> {
  return JSON.parse(new TextDecoder().decode(unb64(token.split('.')[1] ?? '')));
}

export async function gzip(data: Uint8Array): Promise<Uint8Array> {
  return pipe(data, new CompressionStream('gzip'));
}

export async function gunzip(data: Uint8Array): Promise<Uint8Array> {
  return pipe(data, new DecompressionStream('gzip'));
}

async function pipe(data: Uint8Array, stream: CompressionStream | DecompressionStream): Promise<Uint8Array> {
  const out = new Response(new Response(data).body!.pipeThrough(stream as ReadableWritablePair));
  return new Uint8Array(await out.arrayBuffer());
}
