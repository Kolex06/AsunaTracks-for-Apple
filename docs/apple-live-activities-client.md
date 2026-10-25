# Automatic Watching Now: Apple client integration

Local implementation, not deployed or enabled. The normal app still follows actual Watching Now while it is open. Push mode is dormant by default.

## Implemented

- Shared ActivityKit attributes now have optional `deliveryID`, compatible with old activities.
- The iOS app delegate starts observation on launch, including background launches. The coordinator enumerates existing activities and observes activity, push-to-start token, per-activity update token, and ended/dismissed streams.
- Push mode uses the backend as the sole automatic-start authority. It does not create a competing foreground activity.
- The app reuses its native `asunatracks_session` cookie as a bearer only after `/public/api/me` validates the same account. It stores that credential in a private, device-local Keychain entry accessible after first unlock. No password or APNs token is stored in UserDefaults or printed to logs.
- Explicit account consent and an account/environment-specific installation UUID are stored separately. Token events register/rotate through the backend contract; unconfirmed token registrations retry at foreground reconciliation. Account-generation guards reject late registration results.
- Opt-out disables the device registration and ends managed activities locally. Sign-out then revokes the same website/bearer session through the existing logout API and clears local credentials even if the server cannot be reached.
- The coordinator downloads artwork after remote activity registration and refreshes the existing presentation without starting a new activity. Foreground playback polling stops while push mode owns automatic starts, and switches back on when push mode is disabled.
- Paused playback retains time formatting. Small Live Activity presentations use a compact layout for the Watch Smart Stack rather than the full phone layout.

## Activation prerequisites

1. Finish backend deployment/configuration only when explicitly authorized. Its registration routes are currently unpublished; production may return 404, and an unconfigured backend returns 503 for token writes.
2. Add Push Notifications capability with valid Apple provisioning for the iPhone/iPad app. Keep the existing Live Activities configuration. This change does not add an `aps-environment` entitlement automatically, so existing development builds remain buildable.
3. Add the app Info.plist string `AsunaLiveActivityPushEnvironment`, set to `sandbox` for development provisioning or `production` for production provisioning. Match the backend configuration. Do not choose based only on Debug versus Release: a development-signed Release build still uses sandbox APNs.
4. Open Account and explicitly enable **Automatic Lock Screen updates**. The app validates the current session and checks backend availability before saving consent. Login alone does not enable push mode.
5. Test start, token rotation, update, pause, stop, dismissal, opt-out, logout, session expiry, background launch, and paired Watch Smart Stack behavior on real provisioned devices. These end-to-end checks have not been completed.

To switch a previously enabled installation back to foreground-only mode, opt out before removing the push configuration, so the server receives the device DELETE.

## Wire contract

`LiveActivityService` uses an isolated bearer-only URLSession, without website cookies and without following redirects. All identifiers are validated UUIDs before requests. Start/update APNs tokens are hex-encoded Data (16–512 bytes).

- `GET /public/api/me`: verify bearer ownership.
- `PUT /api/apple/live-activities/devices/{installation}`: `{enabled:true, environment, push_to_start_token}`.
- `POST /api/apple/live-activities/devices/{installation}/activities`: `{delivery_id, activity_id, push_token}`.
- `GET /api/apple/live-activities/devices/{installation}`: availability/registration state.
- `DELETE /api/apple/live-activities/devices/{installation}/activities/{delivery}`: report ended/dismissed activity.
- `DELETE /api/apple/live-activities/devices/{installation}`: opt out before local logout.

The attributes use Swift's default Codable property names, including `item.mediaID`, `item.imageURL`, and `deliveryID`. `ContentState.updatedAt` uses Swift's default 2001 epoch, while APNs envelope timestamps use Unix/1970 seconds. Do not apply the general API snake-case/date strategy to ActivityKit attributes/content.

The backend handoff was verified from the gaming-PC chat against its source. Its private APNs credentials are not part of this project. `GET.available` does not establish successful Apple delivery.

[Apple: starting and updating Live Activities with push notifications](https://developer.apple.com/documentation/activitykit/starting-and-updating-live-activities-with-activitykit-push-notifications)
