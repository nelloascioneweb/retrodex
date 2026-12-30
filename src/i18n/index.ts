/* eslint-disable import/no-named-as-default-member -- i18next is used through its default instance */
import AsyncStorage from '@react-native-async-storage/async-storage';
import { getLocales } from 'expo-localization';
import i18n from 'i18next';
import { initReactI18next } from 'react-i18next';
import { Platform } from 'react-native';

import { desktopBridge, isMac } from '../../modules/retrodex-engine';

import en from './locales/en.json';
import es from './locales/es.json';
import fr from './locales/fr.json';
import it from './locales/it.json';

/**
 * To add a language: create `locales/<code>.json` with the same keys as
 * `it.json`, import it here and add it to `resources` and `LANGUAGES`, and in
 * app.json to `ios.infoPlist.CFBundleLocalizations` and `locales` (App Store).
 */
export const resources = {
  it: { translation: it },
  en: { translation: en },
  es: { translation: es },
  fr: { translation: fr },
} as const;

export type LanguageCode = keyof typeof resources;

/** Languages shown in Settings, each written in its own language. */
export const LANGUAGES: { code: LanguageCode; name: string }[] = [
  { code: 'it', name: 'Italiano' },
  { code: 'en', name: 'English' },
  { code: 'es', name: 'Español' },
  { code: 'fr', name: 'Français' },
];

/** `system` means "follow the phone language". */
export type LanguagePreference = LanguageCode | 'system';

const STORAGE_KEY = 'retrodex.language';
const FALLBACK: LanguageCode = 'en';

function isSupported(code: string | null | undefined): code is LanguageCode {
  return !!code && code in resources;
}

/** First phone language we have a translation for, otherwise English. */
export function systemLanguage(): LanguageCode {
  for (const locale of getLocales()) {
    if (isSupported(locale.languageCode)) return locale.languageCode;
  }
  return FALLBACK;
}

i18n.use(initReactI18next).init({
  resources,
  lng: systemLanguage(),
  fallbackLng: FALLBACK,
  interpolation: { escapeValue: false },
  returnNull: false,
});

// The computer app: the texts that talk about the phone have their own version
// in the `pc` section of each language file, and on a Mac some more in `mac`.
if (desktopBridge()) {
  for (const [code, { translation }] of Object.entries(resources)) {
    i18n.addResourceBundle(code, 'translation', translation.pc, true, true);
    if (isMac()) i18n.addResourceBundle(code, 'translation', translation.mac, true, true);
  }
}

// iPhone and iPad: what the App Store wants said differently (no invitation to
// download games) is in the `ios` section of each language file.
if (Platform.OS === 'ios') {
  for (const [code, { translation }] of Object.entries(resources)) {
    i18n.addResourceBundle(code, 'translation', translation.ios, true, true);
  }
}

export async function loadLanguagePreference(): Promise<LanguagePreference> {
  const saved = await AsyncStorage.getItem(STORAGE_KEY);
  const pref: LanguagePreference = isSupported(saved) ? saved : 'system';
  await i18n.changeLanguage(pref === 'system' ? systemLanguage() : pref);
  return pref;
}

export async function setLanguagePreference(pref: LanguagePreference) {
  if (pref === 'system') await AsyncStorage.removeItem(STORAGE_KEY);
  else await AsyncStorage.setItem(STORAGE_KEY, pref);
  await i18n.changeLanguage(pref === 'system' ? systemLanguage() : pref);
}

export default i18n;
