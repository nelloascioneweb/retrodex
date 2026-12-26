/**
 * Settings, "Games screen": the player can hold the phone upright for RPG and
 * GBA games, with the picture above and the buttons under it. Sideways unless
 * chosen; a DS game turns with the phone whatever is chosen here. The choice
 * stays on this phone.
 */
import AsyncStorage from '@react-native-async-storage/async-storage';

const UPRIGHT_KEY = 'retrodex.gamesUpright';

let upright = false;
const loaded = AsyncStorage.getItem(UPRIGHT_KEY)
  .then((saved) => {
    upright = saved === 'true';
  })
  .catch(() => {});

/** The choice as known now: read when a game starts, long after the app did. */
export function gamesUpright(): boolean {
  return upright;
}

export async function isGamesUpright(): Promise<boolean> {
  await loaded;
  return upright;
}

export async function setGamesUpright(value: boolean): Promise<void> {
  upright = value;
  await AsyncStorage.setItem(UPRIGHT_KEY, value ? 'true' : 'false').catch(() => {});
}
