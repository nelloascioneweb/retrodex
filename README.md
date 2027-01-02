<p align="center">
  <img src="assets/images/logo-rounded.png" width="128" alt="Retrodex logo" />
</p>

<h1 align="center">Retrodex</h1>

<p align="center">
  Free, open-source player for RPG Maker XP fan games, GBA and DS.<br/>
  Import a game and its translation patch in one tap and play it in your language.
</p>

<p align="center">
  <b><a href="https://retrodex.it/en">retrodex.it</a></b> ·
  <a href="https://play.google.com/store/apps/details?id=io.github.nelloascioneweb.retrodex">Google Play</a> ·
  <a href="https://apps.apple.com/app/id6849369371">App Store</a> ·
  <a href="https://github.com/nelloascioneweb/retrodex/releases/latest">Latest version</a> ·
  <a href="https://retrodex.it/en/guide">Guide</a>
</p>

<p align="center">
  <img src="site/static/img/library-en.webp" width="260" alt="The Retrodex Library, with the last played game on top and the others as pixel-art cartridges" />
</p>

---

| Platform | State |
| --- | --- |
| Android (64-bit) | On [Google Play](https://play.google.com/store/apps/details?id=io.github.nelloascioneweb.retrodex) and as an [APK](https://github.com/nelloascioneweb/retrodex/releases/latest) |
| iPhone and iPad | On the [App Store](https://apps.apple.com/app/id6849369371) |
| Windows (64-bit) and Mac (macOS 13 or later) | [Installer and disk image](https://github.com/nelloascioneweb/retrodex/releases/latest) |

## What it does

1. You download a fan game and, optionally, a fan-made translation patch from their creators' official pages.
2. In Retrodex you pick the files as they are: `.zip`, `.rar`, `.7z`, or a GBA or DS ROM.
3. Retrodex extracts them, applies the patch (plain file patches, ROM patches, and Windows-installer patches that
   adapt the game's files), fixes the known Windows-only bits at run time and adds the game to your library.
4. You tap the game and play, with on-screen controls or a gamepad.

- **RPG Maker XP games**, Essentials included, run on [mkxp-z](https://github.com/mkxp-z/mkxp-z). Games keep their files:
  Win32API calls, letter case in file names and old Ruby syntax are handled at run time.
- **GBA and DS games** run on [mGBA](https://mgba.io) and [melonDS DS](https://github.com/JesseTG/melonds-ds), in the same Library and with the same buttons.
- **Library:** last played game first with *Continue*, the others as pixel-art cartridges, play time,
  patch language and author, covers (from the game, from [SteamGridDB](https://www.steamgriddb.com) or picked from the phone).
- **Saves:** safety copies on the device, export and import from the Library, and an optional sign-in (Google or Apple)
  that keeps them in the cloud, to start on the phone and continue on the computer.
- **Subtitles** in the language of the app over games in another one (Italian, English, Spanish, French), off until you turn them on,
  game by game. The translation is made on the device; its language is downloaded once.
- **Languages:** Italian, English, Spanish and French.

Retrodex is a generic player, like a video player for movies:
**it does not include or link to any game or patch.** You only use files you already have.

## Tech stack

- [Expo](https://expo.dev) (SDK 58) + React Native + TypeScript, [Expo Router](https://docs.expo.dev/router/introduction/) for navigation
- [i18next](https://www.i18next.com/) for translations (Italian, English, Spanish and French)
- [mkxp-z](https://github.com/mkxp-z/mkxp-z) as the RPG Maker XP engine, starting from the Android work in [warmwinter/mkxp-z](https://codeberg.org/warmwinter/mkxp-z); built on GitHub Actions (`.github/workflows/engine.yml`, patches in `engine/patches/`) and shipped as a local Expo module (`modules/retrodex-engine`)
- [mGBA](https://mgba.io) and [melonDS DS](https://github.com/JesseTG/melonds-ds) for GBA and DS games, built by `.github/workflows/emulators.yml` with the patches in `emulators/`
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

Covers come from SteamGridDB through a small Supabase function (`supabase/functions/`), which keeps the API key out of the app.

Project layout:

```
src/app/          screens (Expo Router: one file = one screen)
src/components/   shared UI
src/constants/    colours and spacing
src/i18n/         translations: one file per language in locales/
src/lib/          play time, language badge, cover art, updates, error reports
modules/retrodex-engine/  native module: engine activity, import, patches, saves,
                          run-time fixes (android/src/main/assets/retrodex/win32_wrap.rb)
engine/patches/   changes to mkxp-z applied by the engine build
emulators/        GBA and DS emulators: versions, patches, build
site/             the website, retrodex.it (see site/README.md)
assets/images/    app icon, adaptive icon layers, splash
```

## Translating the app

All UI text lives in `src/i18n/locales/`. To add a language, copy `en.json` to `<code>.json`
(for example `de.json`), translate the values, then register it in `src/i18n/index.ts`.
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

Subtitles are translated by [Bergamot Translator](https://github.com/mozilla/bergamot-translator) with the
[models of Firefox Translations](https://github.com/mozilla/firefox-translations-models), both by Mozilla under the
[MPL 2.0](https://www.mozilla.org/MPL/2.0/). The models are not changed; the app downloads the ones it needs from the
[release `subtitles-1`](https://github.com/nelloascioneweb/retrodex/releases/tag/subtitles-1).
