This is an Expo/React Native mobile application. Prioritize mobile-first patterns, performance, and cross-platform compatibility.

## Expo has changed — do not trust your training data

Expo ships breaking changes every SDK release. APIs you remember are likely renamed, moved, or removed. Before writing any code that touches an Expo, EAS, or React Native API:

1. Read the major version of the `expo` package in `package.json`.
2. Fetch the matching versioned docs: `https://docs.expo.dev/versions/v<major>.0.0/`
3. For anything else, fetch https://docs.expo.dev/llms.txt — an index of all Expo docs with corrections to common LLM misconceptions. Follow its links to the specific page you need; never answer from memory.

## Commands

Use `bunx` instead of `npx` if the project uses bun (`bun.lock` present).

```bash
npx expo install <package>  # ALWAYS use instead of npm/yarn/pnpm/bun add — resolves SDK-compatible versions
npx expo start              # start the dev server
npm run lint                # lint (writes the generated preload file first)
npm run typecheck           # typecheck (same)
npx expo-doctor             # diagnose dependency and config issues
npx expo install --fix      # fix incompatible package versions
```

Run lint and typecheck before declaring any task done.

## Navigation & Routing

- Use **Expo Router** for all navigation. Routes live in `src/app/` — every file there is a screen, `_layout.tsx` files define navigators. Keep non-route code (components, hooks, utils) outside `src/app/`.
- Import `Link`, `router`, and `useLocalSearchParams` from `expo-router`.
- Docs: https://docs.expo.dev/router/introduction.md

## Building with EAS

Use EAS to build, sign, and submit the app in the cloud (`eas build`, `eas submit`) and to ship over-the-air updates (`eas update`) — no local Xcode or Android Studio required. Run EAS CLI as `bunx eas-cli <command>` in Bun projects, or `npx eas-cli@latest <command>` otherwise; substitute that for bare `eas` in docs examples.
Docs: https://docs.expo.dev/eas/index.md

## Rules

- If `ios/` and `android/` directories do not exist, they are generated (Continuous Native Generation). Never create or edit them by hand — configure native behavior in `app.json` and config plugins.
- Expo Go only includes its bundled native modules. After adding a library with native code, the app needs a development build: `npx expo run:ios|android` locally, or `eas build --profile development`.
- Prefer recommended Expo modules over third-party libraries, and check your available skills before adding dependencies. Docs: https://docs.expo.dev/versions/latest/index.md

## Retrodex project notes

- UI text must come from `src/i18n/locales/*.json` (Italian is the main language, English the fallback). Never hard-code user-facing strings.
- Never use the word "Pokémon" in the app name, UI, icons or package identifiers. Never bundle or link games or patches.
- Android package: `io.github.nelloascioneweb.retrodex`. Single dark theme, colours in `src/constants/theme.ts`.
- The SDK registry hosts (api.expo.dev, docs.expo.dev) may be blocked in sandboxes: pick versions from `node_modules/expo/bundledNativeModules.json`.

- Corrections without a new version go out with `scripts/ota.sh "what it corrects"`, never with `eas update` alone: it also reaches Windows and Mac (branch `ota/<version>`, desktop-update.yml). New versions: the computer app installs them from the GitHub release, which needs `latest.yml`, `latest-mac.yml` and the Mac `.zip`.
- `scripts/ota.sh --computers "what it changes"` reaches Windows and Mac only, for what phones do not have (code behind `$RETRODEX_DESKTOP`).
- `scripts/ota.sh` takes its turn on GitHub before it publishes anything. If it answers that another correction is ahead, start again from that commit: never force a push, never publish with `eas update` to get around it.
- A correction goes over the air only from code that is already in a pull request to `main`. `scripts/ota-in-main.sh` lists the corrections that `main` lacks, and the release draft stops on them. One that is over the air on purpose and must not reach `main` goes in `scripts/ota-only.txt` with its reason.
- `modules/retrodex-engine/src/preload.generated.ts` is not in the repository: `metro.config.js`, `npm run lint` and `npm run typecheck` write it from `win32_wrap.rb`. Never commit it. A branch older than this rule that changed it conflicts on merge: `git rm` the file.
- Do not open a pull request on top of another pull request's branch. If one is stacked anyway, merge both with a merge commit, never a squash: a squash of the lower one puts the upper one in conflict.
- New functions close one day before a version: after that only corrections enter it, in one merge.
- "Mac app" builds on a branch only when the branch changes what the Mac app is made of. A branch that changes only `win32_wrap.rb`, its Ruby tests or phone-only code skips it; `main` always builds.
- "All games on Android" plays every real game at each change of `win32_wrap.rb` (Linux machines, about an hour and a half) and compares what the corrections say with `engine/android/test/games/expected/<game>.txt`. A wanted change of a correction's log line goes in those lists too; to try a few games while working, write their names in `engine/android/test/games/GAMES` and empty it again before merging. Its logs are public: never print a game's words, files or pictures.
- A page may run in an older computer app of the same version: check that a function of `DesktopBridge` exists before calling it.

### Before calling a feature done

Go through these without waiting to be asked, fix what is missing, and say what was not tried:

- **Devices**: Android, iPhone and iPad, Windows, Mac.
- **Input**: touch, keyboard, mouse, controller (there from the start, connected later, unplugged while playing). A controller has the phone's buttons, and texts name what the player is using now.
- **Games**: RPG Maker (old and new Essentials), GBA, DS; with and without a patch; another version or patch.
- **First steps**: empty Library, no account, a new device whose saves are already in the cloud. Every screen says what to do next.
- **Trouble**: no network, slow server, app closed or battery dead half way, full disk, wrong file. Never lose a save; never start from zero without saying so.
- **Current players**: an update changes nothing they did not ask for.
- **Coherence**: the same thing has the same name and place everywhere, and one implementation.
