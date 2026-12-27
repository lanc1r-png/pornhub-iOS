# Stages 07–08: playback engine, detail page and comments

## 07 — Player Engine
- AVPlayer state, cancellable source lookup, per-item observation, buffering, seek-before-play during quality changes and timeout/retry now live in PlayerEngine, not in the page controller.
- The adaptive option is offered when the existing source exposes it. An explicit saved quality remains preferred; the automatic fixed-stream fallback chooses up to 720p (480p with Low Power Mode) without transcoding available media.
- Native AVKit controls support scrubbing, full-screen and explicit PiP; the page also has ten-second seek buttons. Background audio mode is configured for PiP; ordinary background playback pauses, explicit external playback can continue. Phone landscape support is limited to video/player presentations.
- Native playback resume uses a purgeable, bounded local cache (64 hashed video keys, seven-day lifetime, file protection, excluded from backup; no titles, URLs or uploads). Completed/near-end videos restart. Web fallback position is not guaranteed because the external player has no native resume API.
- Native lookup errors can fall back to the existing web player. Native item failures and timeouts offer explicit retry/web actions; stale item callbacks and navigation requests cannot mutate a new player. Backgrounding or leaving a page stops ordinary web playback.
- Audio volume observation uses a token and sends UI notifications on the main queue. Stage 02 privacy/PIN migration is still deferred.

## 08 — Video page, comments and related items
- Compact system-styled actions, statistics, expandable categories/tags, author status, independent retry states and explicit close button. All original metadata and actions are retained; existing bookmarks and content preferences are unchanged.
- Comments are now a native medium/large sheet, with popular/new sorting, reusable rows, local deduplication and cancellable page requests. The existing endpoint's page parameter is used; an empty or repeated page terminates pagination. Actual provider pagination must be verified on device.
- Related results use adaptive one/two/three-column lightweight cards, original thumbnail URLs, deduplication, six-at-a-time disclosure and independent retry.
- Author page has a native navigation bar, adaptive grid, image reuse cancellation and pagination error/retry states. If active content preferences cannot be checked because full metadata lookup fails, opening that item is withheld rather than bypassing those preferences.

## Verification to run on iPhone
- Clean install and update: original PIN, bookmarks, categories and filters, saved quality still work.
- Play several available resolutions, change quality while playing and paused, change it rapidly, seek forward/back, finish and reopen, dismiss/reopen; check native resume position and startup.
- AirPlay, explicit PiP start/stop/restore, fullscreen and landscape return, background/foreground without PiP, phone/audio interruption/headphone removal. Verify no simultaneous Reels audio or orphan playback.
- Offline/slow network, native timeout, web fallback and retry. The external embed may not expose errors or resume position to AVKit; verify provider behavior.
- Details with missing metadata, owner unavailable, related empty/failure/retry; long localized title, Dynamic Type and VoiceOver; related/author navigation with existing content filters active.
- Comment first/more pages and popular/new switch while loading; duplicate-only/end, empty results, error/retry and sheet dismissal. No assumption that the remote endpoint supports every requested page.
- Existing Foundation regression harness adds tests for selection policy, cache expiry/capacity/clearing and comment parser fixtures. Linux environment provides parsing only, not UIKit compilation or execution. No measured performance numbers are claimed.
