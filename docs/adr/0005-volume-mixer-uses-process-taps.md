# Volume Mixer uses Core Audio process taps, not a virtual audio driver

Per-app volume uses the Core Audio process taps added in macOS 14.2. Each changed app gets a tap that mutes its original output, plus a private aggregate device that plays the audio back at the chosen gain. This needs no driver install, no admin password and no reboot.

Other options considered:
- A virtual audio driver, like BackgroundMusic or SoundSource use. Rejected because it needs an admin install, breaks across macOS updates, and stays installed even when the tool is off.
- Changing each app's own volume through scripting. Rejected because only a few apps, such as Music and Spotify, support it.

Taps have their own trade-offs, recorded in ADRs 0006–0008. The API details found while testing are in `docs/notes/core-audio-process-taps.md`. Keep them: they aren't documented anywhere else.

## Consequences

- An untouched app (100% and not muted) is never tapped, so the tool costs nothing for apps the user hasn't changed.
- Gain is volume², and changes ramp over 20ms.
- Taps are rebuilt when the output device changes. If a rebuild fails, Sidekick tries once more, then removes the tap. An app must never be left silent.
