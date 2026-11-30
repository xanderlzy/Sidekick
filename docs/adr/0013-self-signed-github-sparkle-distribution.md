# Releases are self-signed, hosted on GitHub, and updated with Sparkle

Sidekick isn't in the App Store and isn't notarized. Releases are signed with a stable local certificate ("Sidekick Self-Signed", made by `scripts/make-cert.sh`) and published as GitHub release zips. Updates come through a Sparkle appcast (`scripts/release.sh`). This is the same setup Parrot used, and the Mac App Store was ruled out from the start. Signing with the same identity every time keeps macOS permissions granted from one update to the next.

The cost is that users have to click Open Anyway the first time they open the app. The bundle ID `com.sidekick.app` and the signing identity must not change, or every user loses their permissions.
