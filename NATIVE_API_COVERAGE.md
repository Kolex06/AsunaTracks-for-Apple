# Native API coverage

Local work, 24 October 2026. Nothing in this pass is published or deployed.

## Replaced website destinations

| Surface | Native behavior | Server contract |
| --- | --- | --- |
| Collections | Cards/detail, create/settings, like/follow, copy, add titles, guide notes/private editor notes, reordering, collaborators, suggestions/review/removal, comment editing/deletion | `/api/collections`, collection subresources, `/api/collections/comments/{id}` |
| Messages | Conversations, user search, conversation view, send/edit/delete, retained drafts on failure | `/api/messages`, `/api/messages/users`, `/api/messages/{username}`, `/api/messages/message/{id}` |
| Notifications | Unread counts, mark one/all read, native destination links | `/api/notifications`, `/api/notifications/read` |
| Playback Progress | Saved episode/movie positions, filters, position editing, manual entry, mark watched/remove, foreground refresh | `/api/playback-progress`, `/api/search` |
| Wrapped | Available years, real summary counts, top anime/manga, genre counts, monthly chart, share link | `/api/wrapped` |
| Points Store | Catalog, owned/category/search filters, buy confirmation, equip/unequip, server points and preference refresh | `/api/store`, `/api/store/items/{id}/{buy,equip}`, `/api/store/unequip` |
| My Edits | Status/note search, original/current/proposed values, rejection reasons | `/api/suggestions` |
| Catalog corrections | Media/character text correction forms; only changed fields submitted; server approval status | `POST /api/suggestions` |
| Community map | Native MapKit map; only server-permitted public identities/coordinates; anonymous profiles stay anonymous | `/api/users/map` |
| AMVs | Feed/search/liked/saved filters, native playback or inline WebM, like/bookmark, comments/replies | `/api/amvs/media`, AMV comment/save subresources, `/api/social/like/amv/{id}` |

Profile's Explore shortcut exposes these sections on iPhone/iPad. Mac uses its existing sidebar. Existing catalog, discovery, list, schedule, profile, community and episode APIs remain in use.

## Guardrails

- Requests use the app's existing authenticated HTTPS session. No passwords, tokens or private response bodies were copied into fixtures or logs.
- Views invalidate displayed private data when the account changes. Async writes check the originating account before applying results. Collection management controls follow server permissions, with server-side authorization remaining authoritative.
- Destructive collection/message/playback actions and point purchases have explicit UI confirmations. Verification did not press these controls or send any live writes.
- Failed writes retain drafts and request a refresh before another submission, rather than retrying automatically.
- Refreshes retain the current content and use request-generation checks. Message search is debounced. Playback/message polling runs only while the destination is active; media playback pauses on leaving its page.

## Still separate

This is expanded native coverage, not a claim that every website endpoint has a native control. Full account/profile upload forms and provider OAuth, external streaming/AI, staff-only administration, media uploads, gifting, backup/restore and linked-tracker connection flows are still outside this pass. Apps/Info/legal/docs are website content rather than confirmed JSON-backed destinations. The embedded website remains available for these flows; no undocumented partial account-settings writes were introduced.

## Verification

- Real public responses checked for collections/suggestions, Store, Wrapped, playback, map and AMV metadata. Website client code checked for exact write routes and payloads.
- New `NativeServicesTests` use sanitized fixtures and a URLProtocol stub for collection tools, messages, notifications, playback, store, AMVs and catalog corrections. All 14 optimized native suites pass.
- Shared Mac/iPhone/iPad compilation and runtime checks are recorded in `UI_REVIEW.md`. A build is not evidence of installation on a physical device.

Runtime follow-up: verified real collection management data on Mac and Wrapped through the iPhone Profile → Explore shortcut. The Mac AMV player uses AVPlayerView after runtime testing exposed a macOS 27.0.1 SwiftUI VideoPlayer framework abort. Rebuilt both platforms; the repaired detail displayed the video and API discussion and navigated away without another crash. These new full-page destinations target Mac/iPhone/iPad; the Watch retains its existing focused list/episode/widget features.
