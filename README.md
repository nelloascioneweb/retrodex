<p align="center">
  <img src="assets/images/logo-rounded.png" width="128" alt="Retrodex logo" />
</p>

<h1 align="center">Retrodex</h1>

<p align="center">
  Open-source mobile player for RPG Maker XP / Essentials fan games (mkxp-z).<br/>
  Import a game and its translation patch in one tap and play it in your language.<br/>
  <b>Android first, iOS planned.</b>
</p>

---

> **Status: early testing (v0.2.3, Android).** The mkxp-z engine runs on Android and large
> Essentials fan games are playable end to end with their translation patch. Not released yet.

## What it does

1. You download a fan game and, optionally, a fan-made translation patch from their creators' official pages.
2. In Retrodex you pick the two archives (`.zip` today; `.rar` and `.7z` planned).
3. Retrodex extracts them, applies the patch (plain file patches, and Windows-installer patches that
   adapt the game's files), fixes the known Windows-only bits at run time and adds the game to your library.
4. You tap the game and play, with on-screen controls or a gamepad.

What works today:

- **Engine:** [mkxp-z](https://github.com/mkxp-z/mkxp-z) as a native module, fullscreen, saves kept per game.
- **Compatibility fixes at run time**, without editing the game: Win32API emulation, file names that
  differ only in letter case (as on Windows), Ruby 1.8 syntax used by old Essentials versions.
- **Library:** last played game first with *Continue*, the others as pixel-art cartridges, play time,
  patch language and author, covers (from the game, from [SteamGridDB](https://www.steamgriddb.com) or picked from the phone).
- **Saves:** export and import from the Library (e.g. to move a save from a PC).

Retrodex is a generic player, like a video player for movies:
**it does not include, host or link to any game or patch.** You only use files you already have.

## Roadmap

| Phase | Goal | State |
| --- | --- | --- |
| 1 · Foundations | Expo app shell, icon, translations, EAS development build | ✅ |
| 2 · Engine | [mkxp-z](https://github.com/mkxp-z/mkxp-z) running on Android as a native module | ✅ |
| 3 · Real-game test | A large Essentials fan game with a translation patch, playable end to end | ✅ |
| 4 · Automatic import | Pick archives, extract, patch, auto-fix, library card with language badge | 🚧 zip done, rar/7z to do |
| 5 · Controls | On-screen touch controls, Bluetooth/USB gamepads, key mapping | ⏳ |
| 6 · First public release | Signed APK on GitHub Releases | ⏳ |
| 7 · Website | Landing page and step-by-step guide | ⏳ |
| 8 · Accounts & cloud saves | Optional, via Supabase | ⏳ |

## Tech stack

- [Expo](https://expo.dev) (SDK 58) + React Native + TypeScript, [Expo Router](https://docs.expo.dev/router/introduction/) for navigation
- [i18next](https://www.i18next.com/) for translations (Italian and English today)
- [mkxp-z](https://github.com/mkxp-z/mkxp-z) as the RPG Maker XP engine, starting from the Android work in [warmwinter/mkxp-z](https://codeberg.org/warmwinter/mkxp-z); built on GitHub Actions (`.github/workflows/engine.yml`, patches in `engine/patches/`) and shipped as a local Expo module (`modules/retrodex-engine`)
- [EAS Build](https://docs.expo.dev/build/introduction/) for Android builds (profile `preview` makes a standalone APK)

## Development

Requirements: Node.js 20 or newer, an [Expo account](https://expo.dev/signup), an Android phone.
Retrodex uses native code, so it runs in a **development build**, not in Expo Go.

```bash
git clone https://github.com/nelloascioneweb/retrodex.git
cd retrodex
npm install

# Build the development app in the cloud (first time, or after native changes)
npx eas-cli@latest login
npx eas-cli@latest build --profile development --platform android

# Install the APK from the link EAS prints, then start the JS server
npx expo start --dev-client
```

Useful commands:

```bash
npm run typecheck   # TypeScript
npm run lint        # ESLint
npm run web         # quick UI preview in the browser (no engine)
ruby modules/retrodex-engine/test/retrodex_path_test.rb   # tests of the engine run-time fixes
```

Optional: set the EAS environment variable `EXPO_PUBLIC_STEAMGRIDDB_KEY` (a free
[SteamGridDB API key](https://www.steamgriddb.com/profile/preferences/api)) to download covers automatically.

Project layout:

```
src/app/          screens (Expo Router: one file = one screen)
src/components/   shared UI
src/constants/    colours and spacing
src/i18n/         translations: locales/it.json, locales/en.json
src/lib/          play time, language badge, cover art
modules/retrodex-engine/  native module: engine activity, import, patches, saves,
                          run-time fixes (android/src/main/assets/retrodex/win32_wrap.rb)
engine/patches/   changes to mkxp-z applied by the engine build
assets/images/    app icon, adaptive icon layers, splash
```

## Translating the app

All UI text lives in `src/i18n/locales/`. To add a language, copy `en.json` to `<code>.json`
(for example `es.json`), translate the values, then register it in `src/i18n/index.ts`.
The app follows the phone language and falls back to English.

## Legal

Retrodex is an independent hobby project. It is not affiliated with, endorsed by or connected to
Nintendo, Game Freak, The Pokémon Company, Enterbrain/Gotcha Gotcha Games or the authors of any fan game.
All trademarks belong to their owners. Retrodex does not distribute copyrighted games or assets.

## License

[GNU General Public License v3.0](LICENSE). The mkxp-z engine is also GPL-licensed.

Retrodex is made of the work of many people: the mkxp-z engine for RPG Maker games, mGBA, melonDS and melonDS DS
for GBA and DS, and the libraries they need. The full list, with authors and licences, is in
[`src/constants/credits.ts`](src/constants/credits.ts) and in the app under Settings, "Components and licences".

Games with MIDI music and no sound bank of their own use
[GeneralUser GS](https://github.com/mrbumpy409/GeneralUser-GS) by S. Christian Collins, downloaded by the app when needed
([licence](src/lib/spare-sound/LICENSE-GeneralUser-GS.txt)).
