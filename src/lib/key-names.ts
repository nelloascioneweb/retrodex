/**
 * On a computer the games read the place of a key, not what is written on it:
 * where an Italian keyboard has Q, a French one has A. Here is what is written
 * on the keys of this keyboard, by the phone button they stand for.
 */
const PLACES = { A: 'KeyC', B: 'KeyX', X: 'KeyZ', Y: 'KeyD', L: 'KeyQ', R: 'KeyW', SELECT: 'KeyA', START: 'KeyZ' };

export type PhoneButton = keyof typeof PLACES;

const names = Object.fromEntries(Object.entries(PLACES).map(([button, place]) => [button, place.slice(3)])) as Record<PhoneButton, string>;

type LayoutMap = { get(code: string): string | undefined };
type Keyboard = { getLayoutMap?: () => Promise<LayoutMap> };

/** The names now; read again every time, because the player can change keyboard. */
export function keyNames(): Record<PhoneButton, string> {
  const keyboard = (globalThis.navigator as { keyboard?: Keyboard } | undefined)?.keyboard;
  keyboard
    ?.getLayoutMap?.()
    .then((map) => {
      for (const [button, place] of Object.entries(PLACES)) {
        const name = map.get(place)?.toUpperCase();
        // Keyboards without Latin letters keep the usual names.
        if (name && /^[A-Z0-9]$/.test(name)) names[button as PhoneButton] = name;
      }
    })
    .catch(() => {});
  return names;
}
keyNames();
