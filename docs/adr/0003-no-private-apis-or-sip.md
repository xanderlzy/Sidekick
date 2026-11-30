# Public APIs only: no private APIs, no SIP, no code injection

Sidekick uses only public macOS APIs. It never asks users to turn off System Integrity Protection, and it never injects code into other apps. This rules out features that need those things. "Keep on Top" was removed on 2026-11-21: the user wanted PowerToys-style pinning, where the real window stays on top, and macOS doesn't allow that without SIP. The version that was built instead showed a ScreenCaptureKit mirror of the window, which wasn't the same thing. Window Manager uses the Accessibility API, not private window-server calls.

If Keep on Top is ever revisited, start with a small test of re-raising the window through Accessibility. Don't bring back the mirror.
