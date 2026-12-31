import { Linking, Platform } from 'react-native';

/**
 * Opens a page in the player's browser. On a computer with a real link: Expo's
 * openURL changes the page of the app's own window, which never leaves the app,
 * and React Native's uses window.open, which up to 0.2.27 was a function of the
 * program's own script. No link opened on Windows and Mac.
 */
export async function openLink(url: string): Promise<void> {
  if (Platform.OS !== 'web') return Linking.openURL(url);
  const link = document.createElement('a');
  link.href = url;
  link.target = '_blank';
  link.rel = 'noopener noreferrer';
  link.click();
}
