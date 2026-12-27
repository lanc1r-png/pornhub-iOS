# Stages 05–06: Native navigation and catalog

- Programmatic scene root and system UITabBarController. Separate UINavigationController stacks retain each tab's position and push history. System UIKit glass on iOS 26+; opaque dark fallback on earlier versions.
- Existing PIN/Face ID/fake PIN flow remains. Tabs and settings are locked before successful authentication. Fake PIN notification is delivered after modal dismissal. No storage migration or change to PIN values.
- Home uses a native search bar, categories control, sort/period menus, three saved density modes, fixed 16:9 thumbnails, pull-to-refresh, failure/retry status and bookmark context menus. Full original thumbnail URLs remain in use. No new dependency.
- Category selection uses a native list with immediate local search, selection restoration and cached/error states. Existing coordinator and filter remain the source of allowed categories.
- Shared design tokens, Reduce Motion image transitions and Reduce Transparency glass fallback. Later screen-specific redesign stages remain deferred.

## Device verification checklist
- Fresh install/new PIN, upgrade with existing PIN, Face ID success/failure, fake PIN: verify no content or navigation is exposed before unlocking and fake screen opens after PIN closes.
- Select a category, enter search, clear the field, apply each sort and period, switch tabs and return; verify selection and scroll state are retained.
- Switch from a video detail deep link to the stars tab; check root/child navigation, back gesture, and return to other tabs.
- Change card density, Dynamic Type (including accessibility sizes), VoiceOver, Reduce Motion and Reduce Transparency. Verify long Russian labels and no clipping, including iPhone portrait.
- Open and close a detail, toggle bookmarks via context menu, switch tabs and verify correct bookmark icon/data. Confirm existing content filters still hide matching results, including cached catalogs.
- Simulate network failure, reload, recover and paginate. Verify no endless failure loop; image quality and URLs are unchanged.
- Switch to Reels, background and foreground, switch away; verify page sizing, safe area, video pause/resume and old gestures.
- Compare cold launch, scroll hitches, memory and energy using Instruments on a physical iPhone. No measurements or device execution were performed in the Linux environment.
