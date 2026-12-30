import '@/i18n';

import { Jersey15_400Regular } from '@expo-google-fonts/jersey-15';
import { PressStart2P_400Regular } from '@expo-google-fonts/press-start-2p';
import { Silkscreen_400Regular, Silkscreen_700Bold } from '@expo-google-fonts/silkscreen';
import { useFonts } from 'expo-font';
import { DarkTheme, ThemeProvider } from 'expo-router';
import { StatusBar } from 'expo-status-bar';
import { useEffect } from 'react';

import { startCloud } from '@/cloud/cloud';
import { AlertHost } from '@/components/alert-host';
import AppTabs from '@/components/app-tabs';
import { CloudScreens } from '@/components/cloud-screens';
import { DropFiles } from '@/components/drop-files';
import { UpdatePrompt } from '@/components/update-prompt';
import { WelcomeGuide } from '@/components/welcome-guide';
import { Colors } from '@/constants/theme';
import { LanguageProvider } from '@/i18n/language-context';
import { showNewVersion, startUpdateChecks } from '@/lib/app-updates';
import { startErrorReporting } from '@/lib/error-report';
import { startNotifications } from '@/lib/notifications';
import { startOnlinePresence } from '@/lib/online-players';
import { checkFixedProblems, startFixedProblemChecks } from '@/lib/resolved-reports';
import { startSpeedReports } from '@/lib/speed-report';

const theme = {
  ...DarkTheme,
  colors: {
    ...DarkTheme.colors,
    primary: Colors.primary,
    background: Colors.background,
    card: Colors.surface,
    text: Colors.text,
    border: Colors.border,
  },
};

export default function RootLayout() {
  // Wait for the pixel fonts before the first render: Android measures text
  // once, so text drawn with the fallback font stays cut ("SCE" instead of
  // "SCEGLI FILE"). If loading fails the app goes on with the system font.
  // Error reports: send the ones saved on the phone (also crashes of the
  // engine) at start and whenever the app comes back to the foreground.
  useEffect(() => startErrorReporting(), []);
  // How smooth the games were, without anything that tells whose phone it is.
  useEffect(() => startSpeedReports(), []);
  // New APK on GitHub Releases or EAS Update ready: popup (and Settings).
  useEffect(() => startUpdateChecks(), []);
  // "Players online now" counter in Settings.
  useEffect(() => startOnlinePresence(), []);
  // "Problem fixed" notice for errors this phone reported.
  useEffect(() => startFixedProblemChecks(), []);
  // The same on the phone's screen, for who asked for it: a tap opens the notice above.
  useEffect(
    () => startNotifications((kind) => void (kind === 'reports' ? checkFixedProblems(true) : showNewVersion())),
    [],
  );

  // Cloud saves: only for players who signed in.
  useEffect(() => startCloud(), []);

  const [loaded, error] = useFonts({
    PressStart2P_400Regular,
    Silkscreen_400Regular,
    Silkscreen_700Bold,
    Jersey15_400Regular,
  });
  if (!loaded && !error) return null;

  return (
    <LanguageProvider>
      <ThemeProvider value={theme}>
        <StatusBar style="light" />
        <AppTabs />
        <UpdatePrompt />
        <CloudScreens />
        <AlertHost />
        <DropFiles />
        <WelcomeGuide />
      </ThemeProvider>
    </LanguageProvider>
  );
}
