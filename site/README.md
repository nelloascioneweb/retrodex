# Retrodex website

The site at https://retrodex.it: plain HTML pages in four languages, written by a small Node script with nothing to install.

```
node build.mjs            # writes dist/, the site to put online
node test.mjs             # checks titles, links, languages, headings and sitemap in dist/
node build.mjs --preview  # writes dist-preview/, one page with a bar to try every screen
```

- `src/strings.js`: every text, page address, title and description, plus the news and the questions
- `src/pages.js`: the pages
- `src/credits.js`: people, components and licences, the same as `src/constants/credits.ts` in the app
- `src/client.js`, `src/world.js`, `src/sprites.js`: windows, animated scenes, characters and creatures
- `src/game.js`, `src/game-map.js`, `src/game-art.js`, `src/story.js`: the little game on the home page. Places are drawn as text in `game-map.js`; every word is in `story.js`, in the four languages
- `src/live.js`: starts a page; `preview/`: the preview
- `release.json`: version, download links and Discord invite
- `vercel.json`: how Vercel builds and serves it. It rebuilds only when this folder changes on `main`.

## At every new app version

1. Publish the release on GitHub, with the `.apk`, `.exe` and `.dmg` attached to it.
2. In `src/strings.js` put the version first in `NEWS`, with its date and 3 or 4 short lines in the four languages.
3. Run `node update-release.mjs`: it writes the new version and links into `release.json`, and set `next` there by hand.
4. Run `node build.mjs && node test.mjs`, then merge into `main`. The build stops if the news is missing.

When a visitor clicks a download, the site also asks GitHub for the newest file. Windows, Mac and cloud saves read "coming soon" while `release.json` has no Windows file.

## Retrodex for macOS 12

`/macos12` (and `/en/macos12`…) is for Macs that stop at macOS 12. No page links to it and search engines skip it.
It exists only while `release.json` has `mac12` (`version`, `url`, `size`): the `.dmg` of the release `macos12-<version>`.

## The demo game

`static/demo/three-lanterns.zip` is Three Lanterns, our own small game that the App Store reviewer downloads from
`https://retrodex.it/demo/three-lanterns.zip`. No page links to it. It is `engine/ios/test/demo`, packed: after a change there, make it again.

```sh
ruby engine/ios/test/demo/make.rb "/tmp/demo/Three Lanterns"
(cd /tmp/demo && zip -qrX three-lanterns.zip "Three Lanterns") && cp /tmp/demo/three-lanterns.zip site/static/demo/
```
