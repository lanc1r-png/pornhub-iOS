# Stages 10 and 11 — Library, profiles and Settings

## Library

- Native searchable library, separate sections for legacy favorites, performers, Watch Later, custom collections, Continue Watching, optional history and saved playback moments. Select multiple rows to add to collections / Watch Later or remove only from the active section. Create, rename and delete collections without affecting other saved data.
- Home card context menus and video detail expose saving to Watch Later / collections. A timestamp can be saved only when native playback exposes a real seekable position; opening a moment explicitly seeks to that position. The web fallback is unchanged and does not pretend to expose progress.
- Existing `videobookmarks` and `starsbookmarks` keys are not migrated or reset. Batch operations use existing JSON models and reject unreadable snapshots. Newly created items are independently stored in Application Support (Library-v1/saved.json). Atomic writes, iOS complete file protection, exclusion from backups, no silent eviction. Up to 150 collections / 5,000 videos per list / 2,000 moments, 32 MiB total.
- History is **off by default**, only recorded by actual native playback (at least five seconds, or completion), kept separately in history.json. Bounded to 200 entries / 30 days / 4 MiB; expired items are pruned on access or subsequent recording. Turning recording off stops new writes; explicit clearing removes previous history without touching other data. Existing seven-day hashed resume cache remains separate, is independently configurable and can be cleared.
- All video lists, collection counts, saved moments and history apply current content metadata filters when read. Saved objects are not deleted by changing filters. Photo filtering uses descriptions supplied by the source; unknown/missing metadata cannot be classified reliably.
- Performer catalog uses a native searchable list with Saved / All filters and shortcut to profiles from video credits. Profiles have stable compact header, native bookmark / website actions, video grid and lazily loaded photos with independent error/retry states. Gallery shows one provider-supplied image at a time with pinch zoom, previous/next, swipe and retry, without creating an image viewer on every cell. No new resource quality reduction; the image resolution is limited by the actual source URL.

## Settings and accessibility

- System grouped sections for appearance, video playback, Reels, content, library/history, storage, privacy, accessibility/language and version. More legible Dynamic Type controls, keyboard/search behavior, accessibility labels and system settings link.
- Existing icon assets and declared alternate icons only; current selection, iOS support check and surfaced change failures. Existing PIN and biometric behavior unchanged.
- Configurable native autoplay, default quality (existing preference key), resume, seek interval (5/10/15/30s) and explicit PiP. Reels source picker shows checked selection; HD/SD, sound and optional preroll use shared preferences without resetting the feed unnecessarily. Resource limits still take precedence over preroll. Cache clearing removes only catalog/image caches, not library or likes.
- English/Russian new strings and clearer Face ID usage text. No PIN/Keychain, backup/export/import, decoy, lock-on-background, or app snapshot privacy changes: Stage 02 remains postponed.

## Verification

Foundation fixtures cover default/persistent preferences, deduplication, collection CRUD, independent removal, moment uniqueness, category filters, opt-in and disabled history, resume entries/completion, expiration, and preservation of unreadable saved files.

Physical iPhone:
- Install over an existing build; compare old bookmarked video/star counts, verify PIN, liked reels and settings remain. Create/rename/delete collection, batch select from filtered search, open saved moment; confirm no cross-section deletion.
- Enable/disable history, play and close several videos, verify Continue Watching resumes, completed items no longer show in Continue, filter changes hide without deleting, clear history and resume separately.
- Test long collections, Dynamic Type/VoiceOver, Reduce Motion/Transparency, rotation/iPad if supported, rapid profile switching, gallery swipe/zoom/retry/load-more and loss of connection.
- Switch icons including system cancellation/error; verify settings survive relaunch; change native quality, seek interval, autoplay, PiP, Reels source/HD/sound/autopreload. Ensure image cache cleanup preserves data and only causes expected re-downloads.
- Profile startup, largest library read/write, scrolling, photo memory/energy and network use with Instruments before claiming improvements.

This is source-level validation and added CI coverage only. An iOS SDK compile, physical-device tests and performance measurements are still required.
