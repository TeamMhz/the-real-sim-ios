# The real sim (iOS wrapper)

Offline iOS app that wraps the browser game in a WKWebView. The game files live in `www/`
and are served from `app://local/` so `fetch()` and saves (`localStorage`) work.

GitHub Actions (`.github/workflows/build-ipa.yml`) builds an **unsigned** `.ipa` on every push
to `main`. Download it from the run's artifacts and sign/install it with Sideloadly using your Apple ID.

To update the game: replace `www/index.html` and `www/assets/`, keeping `lib/three.min.js`
and `fonts.css` as local paths, then push.
