/** The archives a game can be packed in, as the engine names them. */
export const ARCHIVES = ['Game.rgssad', 'Game.rgss2a', 'Game.rgss3a'];

const starts = (bytes: Uint8Array, text: string) => [...text].every((c, i) => bytes[i] === c.charCodeAt(0));

/**
 * True when the engine can open an archive that begins with these 8 bytes:
 * RPG Maker's own (versions 1 and 3), or a zip or 7z with its name. Some
 * authors use an encryption of their own instead (Pokémon Void: "VOIDPAK1").
 */
export function readable(bytes: Uint8Array): boolean {
  if (starts(bytes, 'RGSSAD\0')) return bytes[7] === 1 || bytes[7] === 3;
  return starts(bytes, 'PK') || starts(bytes, '7z\xbc\xaf');
}

/** The engine's words for the same thing, on a computer: it is asked there, not before. */
export const saysUnreadable = (reason: string) => /Failed to mount Game\.rgss(ad|2a|3a) \(unsupported\)/.test(reason);
