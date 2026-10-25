# Native app audit — 23 October 2026

Scope: current local, unpublished Mac, iPhone/iPad, Watch, widgets and Watching Now changes. Findings below come from source review, optimized regression tests, signing/build checks, and the recorded runtime checks. This is not a claim that every device interaction has been tested.

## Confirmed fixes

| Issue | Affected surfaces | Change and evidence |
| --- | --- | --- |
| Offline logout retained the signed-in account | Mac, iPhone, iPad | Clear account/list/widget state locally even if remote logout fails; session cleanup runs in a defer. AccountLifecycleTests covers both offline and successful logout without touching real credentials. |
| Expired sessions looked like offline connections | Mac, iPhone, iPad | Known 401 responses clear local account/widget/session state and return to sign-in. Network failures retain the current account. AccountLifecycleTests covers both cases. |
| Watch widgets omitted other library statuses | Watch widgets | Publish the full server list for Upcoming membership and recently updated widgets; the Watch continuation screen stays active-only. WatchStoreTests verifies both behaviors. |
| Changed cover URLs kept old widget artwork | All widget platforms, Live Activities | Include the cover URL in a stable cache filename. NativeFeaturesTests verifies invalidation without writing the real widget cache. |
| Repeated date parsing during widget sorting | All publishing apps | Parse each timestamp once before sorting; preserve server ordering for ties/unknown dates. Sorting behavior is regression tested. No frame-time performance claim was measured. |
| Old profile/collection/site-section data survived account changes | Mac, iPhone, iPad | Scope visible data and requests to the current account, clear private responses, and discard late results. Account-dependent collection filters reset on sign-out. Code-reviewed and build-checked; interactive real account switching was not performed. |
| Phone-sized Live Activity layout was too tall for small presentations | Watch Smart Stack mirroring | Dedicated compact cover/title/time layout for the small activity family. Paused playback also retains time formatting. Build-checked; actual Watch Live Activity mirroring remains unverified. |
| Discover Release crash during task cancellation | Mac, shared app loading | Previously repaired with Void-result workers. Optimized repeated-cancellation regression remains covered. Clean Mac launch and navigation were verified in the launch repair pass. |

## Verification

- 13 optimized native suites passed across the full existing run and the targeted final reruns: models, profile HTML/snapshots, community API, continuation actions, episode voting, recommendations, Discover cancellation/loading, Watch store/transport, widget actions/schedule, offline account lifecycle and ActivityKit transport.
- Tests use URLProtocol/fake APIs. Widget publishing in action/store tests is stubbed so tests do not overwrite the installed app's real widget data. Test API clients also disable real Keychain persistence/cleanup by default. No real list updates, votes, posts, follows, or APNs registrations were sent.
- Signing configuration tests/preflight cover app, companion Watch, widgets, custom bundle IDs and sharing groups.
- Release iPhone/iPad simulator build includes embedded Watch and widget targets. Signed Mac Release update was installed and its process checked through startup. Final signed physical-device bundle is checked separately in build logs.
- Physical iPhone was unavailable to Xcode during this pass. No physical iPad or Watch was listed. Simulator evidence does not establish installation on those physical devices.

## Watching Now push integration

The Apple client is now implemented against the local backend handoff, with explicit opt-in, background token observation, Keychain credential ownership, server-only automatic starts, rotation/dismissal/logout handling, and account-generation guards. See [client setup and remaining validation](docs/apple-live-activities-client.md).

It remains disabled by default. The backend is not deployed, and Apple APNs provisioning/credentials and actual closed-app/Watch mirroring tests are still required. No production settings or GitHub release were changed.

## Remaining verification

- Real-device media/audio autoplay and stopping on navigation, including WebM behavior.
- Account switching and sign-out across multiple app windows with real sessions.
- Live APNs start/update/end and background wake behavior on provisioned iPhone/iPad, plus Watch Smart Stack.
- Accessibility sizes, keyboard/trackpad interactions, and smaller Watch sizes beyond the screens actually inspected.

Run regression tests on a Mac with Xcode:

```sh
python3 script/test_native.py
python3 Tests/SigningSetupTests.py
python3 script/configure_signing.py --check
```

## 24 October — Collections follow-up

Collections now have website artwork/metadata, adaptive cards shared with profiles, direct card reactions, native creation/settings/copy/add-title workflows, inline comments, title filtering/sorting and Guide/Compact layouts. Cover enlargement is shared by media, character and collection details. See UI_REVIEW.md for runtime evidence and remaining website-only collection tools.

The full optimized native regression run passed all 13 suites after these API/model additions (`/tmp/asuna-collections-verified-tests.log`). Collection request serialization was tested with local URLProtocol responses, without creating posts/collections or changing real likes/follows. Mac and iPhone/iPad Release builds passed, with embedded Watch/widgets included in the mobile build. The Mac update was installed locally. Physical-device installation and advanced collaboration parity are not implied by these results.

Final artwork touch fix was verified in the iPhone simulator (open, zoom, reset, close). Both final Release builds pass; Mac installation/startup was verified. Latest mobile Collections changes are simulator-installed only. No publication occurred.
