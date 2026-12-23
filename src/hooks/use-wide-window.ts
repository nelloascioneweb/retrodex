import { Platform, useWindowDimensions } from 'react-native';

/** The Windows app in a normal window: menu on the left, games side by side. */
export function useWideWindow(): boolean {
  const { width } = useWindowDimensions();
  return Platform.OS === 'web' && width >= 700;
}
