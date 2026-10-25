# v1.0.0-beta.4 — Native API pages and Discover fixes

App version 1.0, build 8 across Mac, iPhone/iPad, Apple Watch and widgets.

- Click any cover in Discover your next favorite to open its native title page. Drag momentum, horizontal trackpad browsing and arrow controls remain available.
- Discover loading and personalized recommendations now keep account-scoped results together; repairs a Mac startup crash during cancelled requests.
- Collections add website artwork, adaptive cards, likes/follows, creation/settings, copying, title suggestions, collaborators, ordering, guide/private notes, and comment management through the API.
- Covers on media, character and collection detail pages open a zoomable viewer.
- New native Mac/iPhone/iPad destinations: messages, notifications, playback progress, Wrapped, points Store, edit history/corrections, community map and AMV discussions. Profile has an Explore shortcut on mobile.
- Fixes a Mac crash opening AMVs by using the native AppKit video player.
- Episode layouts and up/down voting are available in the shared media UI; Watch keeps its focused independent episode/list controls.
- Offline logout and expired-session cleanup, account-switch guards and widget artwork/list updates are more reliable.
- Automatic Watching Now push-client integration is included but disabled by default. Closed-app Live Activity delivery still requires backend deployment, APNs configuration and real-device verification.

Validation: all 14 optimized native suites pass, signing configuration checks pass, and Mac/iPhone/iPad builds have been checked. Cover navigation was verified on Mac and iPhone Simulator; swiping stays in Discover. This does not claim a new physical-device installation or full website parity. See NATIVE_API_COVERAGE.md and UI_REVIEW.md for scope and verification limits.

Mac ZIP is development-signed and not notarized. iPhone/iPad IPA and Watch ZIP require the recipient’s own Apple signing. Device packages exclude private provisioning profiles. No TestFlight invitation is included.
