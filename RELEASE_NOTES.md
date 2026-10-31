# v1.0.0-beta.5 — Media, character and progress improvements

App version 1.0, build 9 across Mac, iPhone/iPad, Apple Watch and widgets.

- Larger character portraits, with About beside the picture under the name on wide screens and a stacked layout on compact screens.
- Inline anime trailers and distinct Grid, Detailed and horizontal wrapping Number episode layouts.
- Episode pictures and media/character covers open a zoomable viewer with Copy Image.
- Continue watching and My List check episode availability before advancing. Shared API checks also protect Watch and widget progress actions.
- Next-episode release notes show local date/time at least 24 hours ahead, then an automatically refreshed hours/minutes countdown. Missing dates and pending release confirmation have explicit states.
- Discover uses a bounded, dynamically refilled request queue and retains same-account content while refreshing. Connection/server errors use readable messages without exposing upstream IP/port diagnostics.

Validation: all 15 optimized native regression suites pass. Mac and unsigned iPhone/iPad builds pass, including companion Watch/widget targets. The character layout was visually checked in the installed Mac app. See UI_REVIEW.md for per-feature checks and physical-device limitations. This release does not claim full website parity or a newly verified physical Watch installation.

Mac ZIP is development-signed and not notarized. The universal iPhone/iPad IPA and Watch ZIP require your own Apple signing; they are not tap-to-install packages. No TestFlight invitation is included. Private provisioning profiles are excluded. Automatic closed-app Live Activities remain disabled pending APNs configuration and real-device verification.
