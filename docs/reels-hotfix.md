# Reels rendering and loading hotfix

## Device report
- The default feed returned metadata and the elapsed-time display advanced, but video showed no picture.
- The second provider remained in a loading state; the third displayed HTTP 404.
- The right-hand controls shifted horizontally between clips.

## Changes and why
- Use a UIView with AVPlayerLayer as its backing layer so UIKit owns the surface dimensions and its bounds are updated in all layout passes. Keep the poster as a separate sibling above the surface. Bind only the actual current cell, detach other visible surfaces before binding, and reconcile bindings after reload/rotation.
- Distinguish a running player clock from the first renderable frame. Keep the poster/loading UI until the layer reports readiness; after 12 seconds of active playback without a ready frame, route the current player through existing bounded fallback/error/retry handling. Cancel the timeout on pause, cell detach, reuse and source change.
- Right action rail uses a fixed width and centered counter labels with bounded font scaling. Its anchors are relative to the cell, not a changing per-cell safe area. Missing counters keep their invisible line space so the button positions remain stable vertically as well.
- Each provider page request has a 30-second deadline, canceled on completion or navigation; stale callbacks are ignored. HTTP 404 has a clear localized source-unavailable message rather than both an error and an empty catalog indication. No provider URLs, content preferences or stored likes are modified.

## Verification
- Static source checks and patch whitespace check only in editing environment; Swift/iOS build and runtime testing pending.
- No live provider requests were made. A provider returning HTTP 404 cannot be repaired by changing the UI alone; the previous stable version used the same endpoint. Do not claim that provider connectivity is restored.
- On iPhone, confirm a visible first frame and advancing playback. Swipe at least 20 clips, pause/resume, switch quality, mute, enter/exit another tab; check that a previous cell cannot receive the active player. Use clips with short/long and absent counters; verify fixed rail center and VoiceOver labels.
- Exercise a slow/offline source and a 404 response: verify bounded loading, specific error and manual retry. Changing source during a pending request must not show the old error or spinner. Verify preferences and local liked reels are preserved across the update.
