# Apple app UI review

This pass reviewed the shared artwork and cards, Discover, Browse/Top, title and character details, My List, account/profile, community, collections, schedule, Watch screens, and widgets. Website-only destinations retain their website UI inside the native browser view.

## Changes

- Artwork fills an explicitly measured frame, including unusual poster dimensions and loading transitions.
- A shared portrait-card layout keeps the cover ratio independent of metadata height. Two reserved title lines and consistent score/count rows align neighbouring cards.
- Character cards use the same layout. Larger text switches media/character grids to one column and increases rail card width.
- Status chips keep readable white text over artwork, with website status colors in their borders. Card outlines are quieter.
- Detail scores and tracking controls stack at accessibility text sizes. Profile actions adapt in the same way.
- My List uses actual update times for its recent sort and has larger progress-button targets.
- Watch progress text wraps, uses stable digits, and clamps gauges to valid bounds.
- Watching and My List widgets offer a background +1 episode button, with account, stale-progress, and completion checks.

## Verification boundaries

The Mac Discover rail was inspected in the running native app and the original cover/title alignment issue was visually resolved. Native Mac, iOS/iPadOS, and watchOS targets build successfully. Model contract and widget action tests run against fixtures and an in-memory fake API; tests never modify a real list. No claim is made that every account state, website destination, text size, or physical Watch has been visually tested.


## Native API sections and Mac sidebar

The Mac profile row is fixed below the scrolling sidebar, with the signed-in avatar, display name, and username. It has no separate background, border, divider, or selection box; selecting Profile accents only its name. The native sidebar uses a hidden list scroll background over an ultra-thin system window material. Sidebar destinations now share one selection state, so choosing Profile clears the previous section highlight. Keyboard navigation still opens the same profile destination.

Seasons, Genres, and Announcements now have API-backed SwiftUI screens on Mac, iPhone, and iPad. Seasons uses `/public/api/seasons` and `/public/api/seasons/{year}/{season}`; Genres uses `/public/api/genres` and opens the existing filtered Browse screen; Announcements uses `/public/api/announcements`. Search, branded loading, refresh, retry, and empty states are included. Other website-backed sections remain as before.

Verified public response fixtures decode successfully. Mac and iOS Simulator builds pass. The updated Mac app was installed, launched, and visually checked: native season/title navigation, Action genre results, announcements, and the pinned Profile destination all work. This pass did not install the update on physical mobile devices or change Watch screens.


## Community loading and role badges

Community retains cards while debouncing and loading a replacement search, uses compact loading for subsequent pages, and reserves space for role badges so staff and regular user cards align. Incoming pages are deduplicated by ID, and outdated request results cannot overwrite a newer section/query. Avatar placeholders use the bundled logo without an individual animation for every picture.

Role badges follow the site's public client styles: purple star shield for Admin, green check shield for Moderator, a gold VIP pill, and an independent faceted gold Sponsor gem driven by `is_sponsor`, drawn using the site SVG coordinates, facets, and sparkle. They appear on Community users, activity authors, and profile headers. Mac visuals verified Admin, Sponsor, and Moderator results and user search replacement. Mac installation/launch, iOS Simulator build, and model contracts pass; no physical mobile installation was performed in this pass.


## Animated artwork and native Community conversations

GIF/APNG artwork now decodes with ImageIO frame delays rather than the static AsyncImage path. The shared renderer covers profile avatars and banners, caches decoded animations within a memory budget, retries failures, and pauses for Reduce Motion/luminance reduction. Community body/attachment media is limited to 420 points high; image/GIF and video attachments use the correct renderer. Mac embedded media forwards wheel events to the native page instead of capturing scrolling.

Activity conversations now load inside SwiftUI, including existing comments, reply context, and native comment/reply editors. Native post creation accepts text and an optional image/GIF/video URL. API like/unlike buttons work on posts and comments, serialize each action, and use server-returned state/counts rather than assuming success. Account changes refresh feed state. Sign-in gates writes; sending remains disabled for empty/invalid input.

Verified Mac install/launch, actual authenticated feed like states, an existing comment, native Reply editor (cancelled unsent), bounded GIF attachment layout, scrolling, and animated avatar frames. Final iOS Simulator build passes. Local URLProtocol tests exercise explicit like/unlike, server counts, post/comment routes, parent IDs, GIF attachment payloads, and rejected writes; contract tests decode a sanitized live conversation fixture. No live post, comment, or like was sent during verification. Physical iPhone/iPad/Watch installations were not updated in this pass. Media upload/GIF search and comment editing/deletion remain outside this change.


## Inline Community writing and reply dropdowns

Post/comment headers share consistent avatar/name/role/username/date treatment. Plain comments render as native selectable text, with tighter spacing and quieter borders. Like and comment actions use compact rounded controls; reply comments carry a quoted preview and slight indentation.

Post creation is a text editor directly in the activity feed, and the main comment editor sits beneath the post in its conversation. Replies expand their own editor directly below the selected comment. Each row retains its unsent draft when collapsed. Closing removes keyboard focus; opening focuses the selected editor. Reply requests keep that comment as their parent ID. Reduce Motion skips the expansion animation.

Editors use a rounded writing surface, native placeholder, collapsible attachment section, explicit attachment preview, and a prominent Post/Send action. Successful submission clears the editor and refreshes API content; failures preserve the draft. Mac installation and expansion/focus were inspected, and the iOS Simulator build passed. No post, comment, reply, or like was published during verification.

## Discover and real For You recommendations

Discover retains the fan carousel and trackpad controls. It now includes the website's upcoming, most-tracked, highest-rated, recent-update and character sections, plus native genre navigation. Rails load independently as they enter the lazy stack; a failed spotlight request does not hide other sections.

For You decodes `personalized`, recommendation labels/reasons, and genre mixes from the existing authenticated `/api/discover/section?section=for-you` route. It preserves server ranking and first-season choices. General results are explicitly labeled Discover picks; signed-out users see a sign-in prompt. No client-side ranking or invented match percentage is used. Recommendations reload on account/list/preference changes, app activation, and explicit refresh. Prior-account results are hidden immediately, and late responses are rejected.

Verified the live signed-in Mac results against the website, recommendation labels and genre-mix filtering. Mac install/launch and iPhone/iPad plus companion Watch simulator builds passed. Local intercepted-request tests cover the response contract, general versus personalized flags, account/list races, logout, and errors. The final app was also installed and launched in the existing iPhone 17e and iPad Pro 11-inch simulators; simulator visuals were not inspected because native Simulator UI access was unavailable. No live account writes were performed. Physical iPhone/iPad/Watch installations and a new GitHub release were not performed in this pass.


## Beta 3 continuation parity and compact cards

Continue Watching/Reading now uses the same responsive card implementation on Mac, iPhone and iPad. The compact layout puts a 70×104 cover beside a two-line title, progress and +1 button, with 12-point padding. It removes repeated status, watched count and separate next-episode rows. Dynamic Type accessibility sizes can expand the title and card; no fixed card height clips larger text. Unknown totals omit the progress bar rather than imply a total. Watch uses its own compact cover rows with direct progress actions.

Intercepted API tests passed for continuation sorting/filtering, stale-tap rejection, account changes, episode/chapter writes, preservation of tracking fields and uncertain refresh failures. Independent Watch store tests also passed. No live account progress writes were used for visual review.

Final compact layout: Mac Release and universal iPhone/iPad simulator builds pass. Installed build 7 on Mac and both phone/tablet simulators. Visually inspected the compact watching and reading layouts on Mac and the compact watching rail on iPad. The iPhone mirror streamed the updated app but became unreliable during scrolling, so full phone visual sign-off remains incomplete. Release archive validation confirms every bundled app/extension is build 7 and the IPA targets both device families. Physical device installation and Watch visual verification were not performed in this pass.


## Episodes and inline sound playback

Episode pages use an adaptive grid with number/title search, All/Unwatched filtering, tracking progress, watched checks and an Up next action. Missing artwork uses an episode-number tile. The action reuses ContinueProgressClient, including fresh-account/list checks and uncertain-write blocking. Episode loading is scoped to media identity as well as section.

The sound WebM shorthand emits autoplay, playsinline, loop and preload=auto without controls or a separate sound button. WKWebView explicitly permits playback without user action and enables inline media on iPhone/iPad. Normal videos retain controls with fullscreen controls suppressed. Playback failures expose the media link. The supplied Catbox URL returned HTTP 206 and real video/webm bytes. Updated parser/widget snapshot tests pass; audible autoplay and physical iPhone fullscreen behavior still require device verification.

Mac verification loaded Hyouka's 22 episodes and showed the account's 6/22 watched state, episode search and All/Unwatched controls. No progress action was sent. The iOS simulator build passes. The preview became unreliable during later scrolling; audible autoplay and physical-device fullscreen behavior are not claimed as verified.


## Narrow episode layouts and media lifecycle

Episode grids cap their minimum column width at the available container width; accessibility text sizes use one flexible column and allow episode titles to expand. Embedded profile/post media is suspended through WKWebView when its SwiftUI view disappears or the scene becomes inactive, and when the representable is dismantled.

Signed iPhone build and Mac/iPad simulator builds passed. The update was installed and launched on the connected physical iPhone. iPhone Mirroring repeatedly timed out, so physical-screen, inline fullscreen and audible playback verification remain incomplete. Native profile-rendering/widget snapshot tests passed. No live progress or community content was changed during checks.

The iPad simulator episode grid was visually inspected: two-column cards, artwork, watched checks and the next-episode control rendered correctly. Narrow containers now stack search/filter controls; accessibility sizes use a menu filter and titles can expand. The search Return key dismisses focus. Final simulator compilation passes. These changes are intentionally unpublished pending the remaining physical playback and accessibility checks.

## Local episode voting and layout update — unpublished
- Added website episode downvote/upvote controls to Grid, Number list, and Detailed list. Selected votes toggle to clear; switching sends the opposite vote. Counts and selection refresh from the authenticated website episode feed after each write.
- Matched `/api/media/anime/{id}/episodes/{number}/vote` and numeric vote values to website JavaScript. Read-only live GET confirmed `votes.up/down/score/user_vote` and nested `pagination.has_next_page`; episode loading now follows that pagination.
- Prevents simultaneous votes on a row, disables signed-out voting, guards account/media changes, and offers read-only Refresh votes after errors instead of repeating an uncertain write.
- Validation: EpisodeVoteTests passed with stubbed requests including payloads, whole/fractional episode paths, clearing/switching, pagination, invalid inputs and 401 rejection. ModelContractTests passed. iPhone/iPad Debug simulator, signed Release device, and macOS Release builds passed; signature verified and update installed on connected iPhone.
- Simulator media page opened, but the preview repeatedly disconnected on scrolling; final voting controls and layout modes still need a stable visual check. No real account votes were submitted during testing. No GitHub publication.
- Earlier Lock Screen work now follows actual Watching Now while foregrounded and renders playback time/episode information. Closed-app push support remains unfinished; the gaming-PC backend chat was located and read, but no message or backend change was sent.

## Local updates across devices and Discover loading — unpublished
- Episode voting now also exists on Watch under Progress → Episodes & votes, with covers, vote totals, selected/clear/switch behavior, independent Watch HTTPS, pagination and safe read-only refresh after uncertain writes. Watch simulator Debug build and signed embedded Watch Release build pass. A DEBUG-only read-only catalog preview is available with `--preview-episodes`.
- Updated the installed Mac app in ~/Applications and verified its signature and running process. iPad simulator installation and launch passed. Physical iPad/Watch were not listed by Xcode; iPhone was unavailable during this pass, so no claim of installing these latest changes on physical iPad/Watch/iPhone.
- Corrected the isolated For You heading: keep it with the loaded recommendations or explicit empty/error/sign-in state, show an AsunaTracks loader while waiting, and avoid showing guest text before account loading completes. Retained the existing recommendation cards after user clarified that the issue was text appearing alone, not card styling.
- Discover rails now prefetch with at most three concurrent requests, publish each completed rail immediately, retain results on reappearance for the current scope, and clear results on account/filter changes. Targeted retries do not restart other rails. Recommendation results avoid automatic re-fetch for two minutes unless account/list/preferences change; explicit refresh still forces a request.
- RecommendationFeedTests and DiscoverLoadingTests pass, including account isolation, fast results before slow rails, independent failure, concurrency limit, scope reset, retries and explicit refresh. iPhone/iPad simulator build passed. Mac update and final signed device builds checked separately in current build logs.
- Live read-only API timing sampled spotlight ~2s, season ~2s, upcoming ~5s, guest For You ~6s. These samples do not establish signed-in latency. Simulator showed loaded carousel, Continue watching and For You controls; no account mutations were performed.
- Final Discover iPhone/iPad Debug simulator, signed Release iPhone/iPad (including Watch), and signed Mac Release builds passed. Mac updater verified the installed app running. Signature verification passed for the physical-device bundle. Physical iPhone retry was rejected by CoreDevice (4016, no assertable device services); the newest update was not installed there.
- iPad simulator inspection confirmed rendered For You recommendations (including reasons) and loaded Spotlight/Airing rails after scrolling. Earlier Watch preview only showed loading at capture time; actual Watch voting layout still needs a stable visual check with loaded data.
- Final iPad screenshot: /tmp/asuna-discover-for-you-ipad.png shows For You heading, genre filters and populated recommendations together. Watch read-only preview subsequently loaded real episode cover/title data (/tmp/asuna-watch-episodes-loaded.png); vote buttons were below the captured viewport and no votes were cast. Temporary simulators and preview helper were shut down.

## Mac launch crash repair — unpublished
- User reported the installed Mac app no longer opened. Signature verified, but repeated crash reports showed SIGABRT / `__cxa_pure_virtual` in Swift concurrency future completion after cancelled Discover requests. The previous two-second process check missed the failure.
- Reworked Discover prefetch into three Void-result workers that publish each section on the main actor, removing actor-isolated payload tuples returned through task-group futures. Maintained bounded concurrency, partial results, cancellation and account-generation guards.
- Optimized (`swiftc -O`) DiscoverLoadingTests pass, including ten repeated cancelled startup/account-switch cycles. Signed Mac Release rebuilt, installed and signature verified. The run script now checks the same process stays alive for 20 seconds and clearly labels this as a process check, not full UI proof.
- Dismissed macOS's crash window-restoration prompt without reopening the crashed window session. Native UI verification then showed populated Discover, Continue watching and personalized For You; switched to Browse and back without a crash. A clean quit/relaunch was separately checked.
- Clean Mac relaunch stayed alive for 30 seconds and native UI showed populated Discover/Continue watching/For You with the signed-in account, without another restoration prompt. No newer AsunaTracks crash report appeared (latest remained 20:26:56, before repair). iPhone/iPad simulator build of the shared task repair also passed.

## 24 October — Collections and artwork (local, unpublished)

- Compared the production Collections page and its public JSON with the native UI. Cards now prefer the site's hero artwork (including animated GIFs), use a four-poster fallback, align at the top of an adaptive grid, and show guide type, tags, owner and activity. Profiles reuse these cards.
- Like/unlike and follow/unfollow are separate card controls rather than nested navigation buttons. Detail controls include counts and selected state. Writes send explicit `enabled` booleans and reread server state; account changes discard late responses. No live reactions were sent during verification.
- Native creation and settings editing, collection copying, and title search/addition use the website API. Editing/settings buttons follow the server's can_edit/can_manage permissions. Account changes dismiss editors. Advanced collaboration, reordering, suggestions and comment editing/deletion remain available through the website tools link.
- Collection details support title search, list/title/year/AsunaTracks-score ordering, Guide/Compact layouts, saved list status/progress, source links and inline comment composition. Ambiguous writes retain drafts and ask for a read-only refresh before another submission.
- Media covers, character portraits and collection detail artwork open a fitted image viewer with animation, pinch/double-tap zoom, scroll/pan, explicit zoom/reset and close controls. Existing browsing-card navigation remains available.
- Verified Mac collection navigation, native editor opening/cancel, card action presence, compact/filter behavior, and cover open/zoom/reset/close. iPhone simulator showed the new profile collection card and detail page; touch-area verification is tracked in the final runtime pass.
- All 13 optimized native suites passed using local stubs. Collection request tests cover explicit reactions, creation/editing, copying, title addition, invalid inputs and request serialization. Signing setup tests and preflight pass. No production data or GitHub release was changed.

Final touch check: iPhone 17e simulator verified profile collection navigation, animated collection artwork opening by touch, 150% zoom, reset to 100%, and close back to the detail page. The initial touch failure was fixed by giving the artwork label an explicit rectangular hit area and removing its hit-testing suppression. Screenshot: `/tmp/asuna-collections-iphone-artwork.png`. Final Mac and iPhone/iPad Release builds pass after the fix; the signed Mac install stayed running through its 20-second startup check. The latest mobile build was installed only in Simulator, not on physical iPhone/iPad/Watch.

## 24 October — Expanded native API coverage (local, unpublished)

- Replaced the remaining confirmed consumer API sections with shared Mac/iPhone/iPad destinations: collection tools, messages, notifications, playback positions, Wrapped, points store, edit history/correction forms, community map and AMVs. Exact routes, scope and remaining website flows are documented in `NATIVE_API_COVERAGE.md`.
- All 14 optimized native test suites passed with stubbed mutations and sanitized fixtures. Signed universal Mac and iPhone/iPad Simulator Release builds pass. The Mac update is installed locally; the iPhone Simulator update launches. No physical iPhone/iPad/Watch installation is claimed.
- Mac runtime loaded the actual Store inventory/owned state/points, Wrapped statistics and titles, saved playback positions and AMV feed. iPhone runtime verified Profile’s Explore toolbar shortcut and real Wrapped data in the compact layout; screenshot `/tmp/asuna-native-api-wrapped-iphone.png`.
- Opening an AMV caught a macOS 27.0.1 abort in `_AVKit_SwiftUI` generic VideoPlayer metadata. Mac now uses a narrow AVPlayerView representable, with page-owned playback and pause/detach on teardown; iOS retains its SwiftUI player. Both platforms rebuilt after this repair. The crash was discovered by runtime inspection, despite passing compilation.
- No real messages/comments/corrections were submitted, reactions toggled, notifications marked read, progress changed or points spent during verification. No GitHub push, release, production deployment or APNs activation.

Post-repair runtime: the native Mac AMV detail displayed the actual video frame and API discussion, then returned to Collections without a crash. No comment or reaction was sent.

Collection tools runtime: loaded the signed-in owner’s seven-title watch-order collection, empty suggestions, collaborator field, reorder/note controls and existing comments with edit/delete controls. No management mutation was performed. Temporary simulator preview was closed and its helper stopped.

## 25 October — Featured carousel cover links (local, unpublished)

- FeaturedShowcase cover buttons now open the clicked title’s native media page, including side covers, with an explicit poster hit area and Open accessibility labels. Existing arrows, drag/trackpad browsing and drag-tap suppression remain in place.
- Mac and iPhone/iPad Release builds pass; Mac installed locally. Verified direct cover navigation to the matching Ghost in the Shell media detail on Mac and iPhone Simulator. No physical-device installation or publication.
- Touch regression check: swiping posters stayed on Discover and settled on Fullmetal Alchemist: Brotherhood (5/9), without opening a detail page. Temporary preview closed and helper stopped.

## 25 October — Loading follow-up (local, unpublished)

Shared API errors now preserve cancellation and show domain-based timeout/offline/connection messages; 5xx errors no longer surface upstream tracebacks. Discover uses two dynamically refilled request slots rather than fixed worker buckets, so an available slot can load later sections while Season waits. All 15 optimized suites pass; current public JSON contracts decoded successfully. Signed Mac and iPhone builds pass. Installed/opened the physical iPhone update and installed the Mac update with a 20-second startup check.

Mac UI inspection during the live backend outage showed the new `asunatracks.space is taking too long to respond` messages and independent remaining loaders. This verifies presentation of failures, not an end-to-end speed improvement: the server was still timing out. The authorized backend chat reports PostgreSQL connection-limit saturation and raw database errors; backend remediation remains local/unpublished until separately authorized for deployment.

Final Discover follow-up: same-account refreshes preserve loaded rail cards, including after a failed refresh; account changes still clear them. Updated optimized DiscoverLoading regression passes. Final signed iPhone and Mac builds pass and both local updates were installed/opened. No new public package or backend deployment was made. Backend investigation identified a historical visitor-table scan plus database connection saturation; production speed remains unverified until that separate backend fix is rolled out.

After the authorized backend rollout, independent public checks returned valid 200 JSON: Spotlight 0.51s, Tracked 0.28s, Season 0.23s, Characters 0.25s. Relaunched the physical iPhone app. Fresh Mac launch visibly populated the hero, Continue watching, personalized For You, season/upcoming rails, Most tracked cards and popular characters, replacing the prior timeout states. These are spot checks; sustained-load testing is not claimed. Final all-15 regression rerun passed.


## 25 October — Episode layouts, trailers, and copying artwork (local, unpublished)

- Episode Grid uses adaptive picture cards; Detailed list uses full-width image/title/date/vote rows. Number list places compact numbered tiles left to right, wrapping with available width; each opens episode details and voting. Runtime checked all three on Mac without changing votes or progress.
- Episode pictures in cards, rows, and number-detail sheets open the shared fitted/zoomable artwork viewer. The same viewer serves anime, manga, novel, character, collection, and gallery artwork. Added Copy image button and image context menu; the clipboard receives original image data plus a native bitmap fallback, not only a URL. Mac cover and episode-image copy actions visibly returned “Image copied”.
- Anime Overview now decodes and displays the API trailer, including raw fallback and older URL-shaped trailer fields. Verified Sword Art Online's actual trailer played inline on Mac (playhead advanced to 14 seconds); leaving Overview removed the player. Trailer URLs are limited to recognized YouTube hosts and validated video IDs.
- Shared-model regressions cover trailer objects, raw fallback, legacy URL/empty strings, round trips, and untrusted hosts. The native run passed 14 suites; DiscoverLoading failed its timing-sensitive first run during concurrent builds and passed its isolated rerun. Signed physical iPhone build and signature verification passed; update installed, but the device was locked when launch was attempted.

Final verification (26 October): universal Mac Release installed and remained running for 20 seconds; iPhone/iPad Simulator Release passed. On iPhone 17e Simulator, confirmed two-column episode picture cards, tap-to-enlarge episode 11, a fitting two-line viewer title with Copy image/Done controls, and visible “Image copied” confirmation. Cover viewer layout also inspected on the phone. No publication.


## 26 October — Continue watching release limits (local, unpublished)

Continue watching now disables the episode action at the confirmed released count and shows Waiting for release. Announced episode totals no longer imply that unaired episodes are available. Visible cards resolve missing list release metadata through the public title API; the quick-action service rechecks fresh list/detail data before saving. Shared API advance also validates missing release data, protecting Watch/widget writes without assuming missing metadata means every episode is out. Widget snapshots retain known availability limits. Manga chapter behavior is preserved.

Five final optimized suites passed: ContinueWatching, WidgetProgressAction, WatchStore, ModelContract, NativeFeatures. Tests cover released/unreleased counts, unknown totals, future titles, missing metadata, stale cards, detail fallback allowing released episodes, and direct transport refusing unaired episodes; no live progress writes. Final signed iPhone/iPad + companion build and universal Mac Release passed. Mac update installed and passed its 20-second startup check. Runtime Mac inspection showed The Ramparts of Ice Season 2 at episode 4 with its next action disabled, while Hyouka episode 7 and Pokémon episode 125 remained enabled. The physical iPhone update installed and launched successfully. No physical iPad/Watch installation or GitHub publication.


## 28 October — My List release controls (local, unpublished)

Library rows now resolve missing release metadata from the title API, disable the quick-action button with a clock/Waiting state when caught up, and offer retry after a failed release lookup. The list uses ContinueProgressClient to recheck fresh account/list/release data before saving. Known server release counts take precedence over a row's older local lookup; manga/novel chapter actions retain their existing limits.

ContinueWatching optimized regression passed again. The Mac update was built/installed on 27 October and passed its startup check; fresh runtime inspection on 28 October confirmed The Ramparts of Ice Season 2 at progress 4 has a disabled clock and Waiting, while Hyouka and Pokémon retain enabled next-episode actions. No live progress was changed. Physical iPhone signing retry failed with No Accounts and missing profiles for app, Watch, and widgets. No iPhone installation or publication is claimed for this My List follow-up.

Final My List follow-up: unsigned iPhone/iPad Release build (including companion targets) passed on 28 October. The signed-device retry still reports No Accounts/missing provisioning profiles, so this My List update was not installed on the physical iPhone. Mac behavior and the fresh-list/release regression were verified as above.


## 28 October — Website-style next-episode date/time (local, unpublished)

Matched the website's Continue Watching/My Day behavior confirmed in the site chat: 24+ hours shows release date and device-local time; under 24 hours shows hours/minutes, refreshed each minute. Added optional next_episode/next_episode_at decoding and a shared deterministic formatter. Missing dates say Date not announced; elapsed timestamps say Awaiting release confirmation, without changing release authorization. Completed anime and manga/novels do not show an anime next-episode note. Continue cards reserve equal space for this note. My List rows share their existing detail lookup for release counts and next-episode metadata; no duplicate per-row request was added.

Three optimized suites passed (ContinueWatching, ModelContract, WidgetSchedule), including the exact 24-hour boundary, hours/minutes, under-one-minute and elapsed states, UTC offset parsing, Oslo post-DST time, Tokyo's next local calendar day, legacy payloads, merging and release-write protection. Universal Mac Release installed and passed its 20-second startup check; unsigned iPhone/iPad Release including companion targets passed. Runtime verified The Ramparts of Ice Season 2 episode 5 at 29 Oct 16:30 in Continue watching, My List, and media detail, matching the live API's 2026-10-29T15:30:00+00:00 instant. Pokémon's next episode/date also appeared, while Hyouka had no next-release label. No live progress mutation. iPhone installation remains blocked by the previously verified missing Xcode account/profiles; no new phone installation or publication.

### 2026-10-31 — Character introduction layout
- Enlarged character portraits from 112 × 164 points to up to 300 × 450 on wide layouts. Name, aliases, and About now share the adjacent column; correction/gallery actions follow the description.
- Available content widths below 620 points stack a centered portrait (up to 220 points wide) above the information. Artwork enlargement/copy behavior is preserved.
- Mac Release and unsigned generic iOS Release builds passed, including companion targets. Initial sandbox builds failed because Swift macro compiler services were restricted; rerunning outside the sandbox passed.
- Updated the installed Mac app and visually checked Yang, Talia: large portrait, About beside it below the name, and actions below the biography. Compact layout was build-checked, not physically verified on iPhone/iPad. No GitHub publication.

### 2026-10-31 — Beta 5 release preparation
- Version advanced consistently to app version 1.0, build 9 for all app/widget targets.
- GitHub Beta 5 packages Mac, universal iPhone/iPad, and Watch downloads. Device archives are unsigned and require recipient signing; the Mac app is development-signed, not notarized.
- Publication is explicitly authorized by the user. Earlier per-feature notes describe the state at their original dates.
- All 15 optimized native regression suites passed for Beta 5.
