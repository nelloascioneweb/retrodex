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

1. Change `cloud/server/DEPLOY` (one line: why) or start "Cloud server deploy".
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
