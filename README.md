# The real sim (iOS wrapper)

Offline iOS app that wraps the browser game in a WKWebView. The game files live in `www/`
and are served from `app://local/` so `fetch()` and saves (`localStorage`) work.

GitHub Actions (`.github/workflows/build-ipa.yml`) builds an **unsigned** `.ipa` on every push
to `main`. Download it from the run's artifacts and sign/install it with Sideloadly using your Apple ID.

To update the game: replace `www/index.html` and `www/assets/`, keeping `lib/three.min.js`
and `fonts.css` as local paths, then push.

## In-app game updates

The app checks `manifest.json` in the public `TeamMhz/the-real-sim-game` repo (pinned to its newest commit)
when it starts and when it comes back to the foreground. If that manifest has a higher `build` than the
game the app is running, an "อัปเดต" button shows in the game. Pressing it downloads only the changed
files (verified by SHA-256) into Application Support, then reloads. Saves are kept.

Release a game update without a new .ipa:
1. Put the new files in `www/` (keep `lib/three.min.js` and `fonts.css` as local paths).
2. `python3 tools/make_manifest.py www <next build number> <label, e.g. v26>`
3. Commit here, and copy the contents of `www/` to the root of the public `the-real-sim-game` repo.

The game can add its own "check for updates" button by calling `window.trsApp && trsApp.check(true)`.
Native changes (Swift code) still need a new .ipa.

## Web version

GitHub Pages (Settings > Pages > Deploy from a branch > main / root) serves the game at
https://teammhz.github.io/the-real-sim-ios/ (the root `index.html` redirects to `www/`).
On iPhone: open it in Safari > Share > Add to Home Screen.
