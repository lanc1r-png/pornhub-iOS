# Stage 03 — architecture and memory

- Class-bound weak coordinator and navigation delegates. Weak captures for reused navigation cells.
- Cancellable requests for list screens, profiles, channels, player metadata and comments.
- Split video detail components and response parsing out of the controller without redesigning the screen.
- Snapshot bookmark lists and cache decoded membership indexes in memory. The existing UserDefaults keys and serialized formats are unchanged; PIN and bookmark migrations are postponed to stage 02.
- Remove Alamofire and AlamofireNetworkActivityLogger after switching application data requests to URLSession. Other dependency versions remain pinned.

# Stage 04 — network and catalog cache

- URLSession client with a serial request registry, independent subscribers to identical GETs, cancellation and a single retry of transient GET failures. POST requests are not retried. Rate limits respect Retry-After, scoped by host.
- JSON decoding and HTML parsing are performed off the UI queue. UIKit callbacks return to the main queue.
- Network-first catalog fallback for the default first page of Home, Categories and Stars when connectivity/temporary server failures occur. No fallback on authentication or permission errors.
- At most three validated catalog files in Caches (4 MiB each, 24-hour lifetime; iOS complete file protection). No search history, access tokens, stream manifests or video files are persisted by this cache. Cache labels mark fallback data. Home pagination is disabled for an offline snapshot until refresh.
- Image prefetch is private to Home, low priority, bounded and cancellable. Reused image cells cancel previous work. Source quality is preserved; existing thumbnail sizes remain intact.

# Verification

The Build IPA workflow runs the Foundation regression harness with simulated URLProtocol responses before building. It covers model round trips, paging, content preferences, request encoding, coalescing, independent cancellation, idempotent retries, host rate limits and cache expiry. No live provider requests are used by those tests.

Device QA remains necessary: repeat navigation and dismissal with Memory Graph, refresh with airplane mode and recover connectivity, rapidly change queries and sources, verify cached catalog labels and existing saved items, and compare the same Release-build launch/scroll/energy traces using Instruments. Actual media availability is dependent on its provider; offline playback/downloads and the full privacy migration are outside these stages. No measured performance numbers are claimed.
