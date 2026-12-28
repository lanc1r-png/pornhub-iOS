# Stage 12 — final stabilization / 2.0 candidate

Stage 02 (PIN/privacy redesign and backup/recovery) remains deferred. No user-data reset, schema change, bundle identifier change, icon-quality reduction, new provider, or changes to the filtering preferences are intentional parts of this stage.

## Changes
- PlayerEngine: identity-scoped seek completions and timeout cancellation, accumulate repeated skip requests, replay after the seek is complete.
- Native playback: acquire a shared audio session for actual playback rather than app launch; relinquish it when paused, finished, or stopped. The fallback web view retains an owner while open because its embedded media state cannot be observed reliably. Reels preroll/muted playback does not explicitly acquire the session.
- Reels: idempotent slot disposal, single explicit play request per active playback interval, suppress stale progress while suspended/seeking, time-limited preload budget after memory pressure. Preserve the active clip identifier, elapsed position and manual pause when releasing a suspended player's slot under memory pressure.
- Images: cap disk cache at 300 MiB / seven days, clear memory cache on memory warnings. These are cache limits, not image compression or lower-resolution requests.
- Catalog: invalidate pending responses' disk-write generation when clearing, report catalog deletion errors. New requests may cache new responses normally.
- Persistence: differentiate missing likes/resume files from unreadable files; do not overwrite invalid resume JSON. Existing user-created data, keys and locations remain unchanged. An invalid optional resume cache can be explicitly cleared in Settings.
- Dependencies: remove two unused pods (including ImageViewer's Fetcher subspec) without bumping SDWebImage/SVPinView. Stop copying three unreferenced DarkIcon PNG variants into the app; original artwork stays in Git. Normalize the top_arrow asset filenames in its manifest to match the checked-in files.
- CI: independent source-validation job, locked CocoaPods installation, unfiltered diagnostic logs, fail on failed Swift compilation/tests, verify expected bundle identifier, arm64 executable and zip integrity before upload, attach SHA-256. Only tag release job grants contents:write. Actual IPA download is an Actions artifact, unsigned, not a signed device installation.
- Version: 2.0 build 3, original bundle identifier unchanged.

## Verification
Local offline: `python3 scripts/verify_project.py` validates source/resource references, asset manifests, version/bundle settings, localization keys and format arguments, Podfile checksum. `git diff --check` checks the patch. The Foundation regression harness adds cache-invalidation, repeated seek/clamping and corrupt resume preservation assertions. Xcode/Swift toolchain is not available in the editing environment; compilation, CI regression results and device behavior are pending.

## Physical iPhone regression checklist
Test the IPA after signing with the same application identity and installation mechanism, without deleting the previous app. Record results for baseline 1.3 and candidate 2.0 on the same iPhone, network and power settings:
- Existing PIN/Face ID, bookmarks, preferences, library collections, saved items and icons remain available; reopen after device lock/unlock. Do not clear application data. Backup/recovery is not part of this stage.
- Launch with existing background audio; browsing should not explicitly activate an audio session. Play/pause, repeated skip, quality switch, rotate, replay, PiP, AirPlay, interruptions and headset removal. Switch to/from web fallback.
- Rapid reels paging, mute/unmute, manual pause, scrub, leave/reenter, background/resume, low-power and memory-pressure behavior; verify no hidden player continues playback.
- Slow or missing network, canceled search, cached catalog, retry, clear cache while a request is in flight, original thumbnail quality and icon selection. Content filters continue to depend on metadata available from the source.
- Instruments App Launch: 5 cold launches and median time to interactive; Allocations/Leaks and Time Profiler: repeated navigation and playback, peak and steady-state RAM; Animation Hitches: scrolling with fixed repeatable data; Energy Log and thermal state: fixed playback and browsing intervals.
- Compare IPA byte size from build summaries, not from estimates. No measured improvement or completed physical regression is claimed before collecting these results.
