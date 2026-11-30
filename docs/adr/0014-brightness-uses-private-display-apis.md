# Brightness is allowed to use private display APIs (an exception to ADR 0003)

The Brightness tool uses two private APIs: DisplayServices to read and set each display's brightness, and IOAVService (DDC/CI) as a fallback for external monitors. There's no public API for a display's brightness. Without it, the Boost can't join macOS's brightness on one 0–160% scale, and F1/F2 can't control external monitors. We accept that a macOS update could break this. When it breaks, the tool falls back instead of failing: brightness up to 100% is left to macOS, and the Boost keeps working as a plain multiplier through public EDR and colour-table APIs.

The exception is limited to these two APIs in the Brightness tool. ADR 0003 still applies everywhere else, and there's still no SIP and no code injection.

## Considered Options

- Boost only, with public APIs (a multiplier on top of whatever brightness macOS has). Rejected by the user in favour of one continuous slider and F1/F2 for every display.

## Consequences

- Use DisplayServices first on every display. In testing it drove a third-party W270 monitor over HDMI, where DDC returned random bytes. Count DDC as working only when a reply is well-formed. See `docs/notes/brightness-spike.md`.
