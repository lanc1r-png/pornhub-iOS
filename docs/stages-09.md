# Stage 09 — Reels 2.0

- Centralize playback in `ReelsPlaybackController`; reusable cells only attach an AVPlayerLayer and load/cancel images. At most one active player and one muted, paused next item (no player per visible cell).
- Start preroll only after the current item is playing. Release the warm item on backgrounding, manual pause, memory pressure, Low Power Mode or serious/critical thermal conditions. Retain the already prepared item during swiping.
- Start at the provider's actual HD stream when available (default), offer SD and label original-only sources honestly. Try at most one alternate URL on failure or a 25-second startup/stall timeout; changing quality for the same item preserves its time and manual pause.
- Tap to pause/play, double-tap to save, long press to temporarily pause, scrub when the item reports a finite duration. Use compact native controls with accessible labels, a contrast gradient, and a Reduce Motion-aware like animation.
- Local liked reels persist independently of the feed in Application Support, with atomic protected writes on iOS, no automatic eviction, and the same content preference rules. Likes do not modify provider-side counts or imply a downloadable/offline file; provider URLs can expire. Limit: 5,000 items or 16 MiB. Stage 02 backup/privacy UI is deferred.
- Stable source/provider IDs deduplicate pages, stale requests are invalidated, and a small bounded number of empty filtered pages is skipped. Existing content preference switches remain in effect.

## Device and CI verification

Foundation regression fixtures cover quality selection, invalid/duplicate URLs, resource budget decisions, seek fractions, local saves, filtering and unreadable-file protection. No live media is used by these tests.

On a physical iPhone, verify:
- Rapid swiping in both directions, repeated tab switching/backgrounding, no duplicate audio, looping, and no player accumulation. Measure Allocations/VM Tracker, Time Profiler and Energy Log against prior release.
- Manually pause, hold/release, scrub, switch SD/HD, unplug headphones, handle audio interruptions, open and dismiss Safari/share. Position, actual quality and manual pause must stay consistent.
- Enable Low Power Mode; check no unnecessary preroll, verify recovery from slow/failed sources and retry UI.
- Save/un-save, restart/relaunch, switch sources, and change filtering; saved items must remain stored but hidden when excluded. Verify empty and error states, refresh and filtered pagination.
- Check normal/Dynamic Type and VoiceOver, Reduce Motion, contrast, safe area and rotation/layout.

Actual startup time, memory, energy consumption, visual layout and playback performance require Xcode/device verification. This document does not claim measurements or a successful device test.
