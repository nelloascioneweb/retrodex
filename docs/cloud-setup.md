# Cloud saves: accounts and going online

The server (`cloud/server`) is a Cloudflare Worker with one small database per
player. It fits the free plan: above the daily limits requests fail until the
next day, nothing is charged. Nothing is online until `cloud-deploy.yml` runs.

## Values needed

GitHub repository secrets (Settings → Secrets and variables → Actions):

| Secret | From |
| --- | --- |
| `CLOUDFLARE_ACCOUNT_ID` | Cloudflare → Workers & Pages → Account Details |
| `CLOUDFLARE_API_TOKEN` | Cloudflare → Account API tokens → template "Edit Cloudflare Workers" |
| `CLOUD_GOOGLE_CLIENT_ID`, `CLOUD_GOOGLE_CLIENT_SECRET` | Google Auth Platform → Clients, type "Web application" |
| `CLOUD_APPLE_KEY_ID`, `CLOUD_APPLE_PRIVATE_KEY` | Apple Developer → Keys, "Sign in with Apple" (whole .p8 file) |
| `APPLE_TEAM_ID` | already there for TestFlight |

`SESSION_SECRET` is created by the first deploy and must never change: it turns
Google and Apple accounts into player ids.

With the server at `https://retrodex-cloud.<name>.workers.dev`:

- Google redirect URI: `https://retrodex-cloud.<name>.workers.dev/auth/callback/google`
- Apple Services ID: `io.github.nelloascioneweb.retrodex.login`, domain
  `retrodex-cloud.<name>.workers.dev`, return URL
  `https://retrodex-cloud.<name>.workers.dev/auth/callback/apple`
- Account deletion page for Google Play: `https://retrodex-cloud.<name>.workers.dev/account/delete`

## Going online

1. Change `cloud/server/DEPLOY` (one line: why) on main or start "Cloud server deploy".
2. Write the address in `PUBLIC_SERVER` (`src/cloud/config.ts`). Until then the
   app hides everything about accounts.
3. New APK, AAB, TestFlight and Windows installer (the native part is new).
4. Google Play: Data safety and account deletion page. App Store: privacy label.

## Windows app

`engine-windows.yml` builds the engine, `desktop.yml` tests the app and leaves
the installer as the artifact `retrodex-windows`. It goes on the same GitHub
release as the APK: the app looks there for an `.exe`. The release also needs
`engine-windows-src.tar.gz` (GPL sources). It is not signed: Windows shows
"unknown publisher" at the first start.

## Mac app

`engine-macos.yml` builds the engine, `desktop-mac.yml` tests the app on an
Apple and on an Intel Mac and leaves `Retrodex-<version>.dmg` as the artifact
`retrodex-mac` (one file for both). It goes on the same GitHub release as the
APK: the app looks there for a `.dmg`. The release also needs
`engine-macos-src.tar.gz` (GPL sources).

Signing starts by itself with two more repository secrets, next to the `ASC_*`
ones of TestFlight:

- `MAC_CERT_P12`: "Developer ID Application" certificate with its key, base64
- `MAC_CERT_PASSWORD`: password of that file

Without them the app works, but at the first start the player has to allow it
in System Settings, Privacy & Security.

## GBA and DS games on Windows and Mac

`handheld.yml` builds the player in `engine/handheld` (the same emulators as on
the phones) and tries it on Windows, an Apple Mac and an Intel Mac.
`desktop.yml` and `desktop-mac.yml` take the last good build of any branch, so
when both start together run the app's workflow again afterwards. The release
also needs `handheld-src.tar.gz` (GPL sources).

## Spare sound bank

Games with MIDI music and no bank of their own download one (`SPARE_SOUND` in
`src/lib/spare-sound/core.ts`). It is on the pre-release
`soundfont-1` (32,319,396 bytes, SHA-256
`9575028c7a1f589f5770fccc8cff2734566af40cd26ed836944e9a5152688cfe`), made by
`app-release.yml`.

## Release

1. Merge into main and wait for "Windows app" and "Mac app" there.
2. Change `docs/release.md` on main: `app-release.yml` prepares a draft release
   with the installer, the `.dmg`, the GPL sources and the notes.
3. Add the signed APK to the draft and publish it.
