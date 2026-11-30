# Sidekick

A menu bar app for macOS that holds a set of small Mac tools ("PowerToys for Mac"). Each tool can be turned on or off. Everything runs on the Mac, with no accounts.

## Language

### The app

**Sidekick**:
The menu bar app that hosts the tools. It has no Dock icon. It also has a Settings window with a sidebar that lists the tools.
_Avoid_: PowerToys, the hub

**Tool**:
A single feature that can be turned on or off, such as Dictation, Window Manager, Volume Mixer or Transcribe. Every tool follows the same contract: a name, a symbol, the permissions it needs, its setup steps, its pages and its menu items.
_Avoid_: module, plugin, feature, extension

**Enabled tool**:
A tool the user has turned on. Only enabled tools run, and the user's choice is remembered between launches. Dictation is the only tool enabled by default.
_Avoid_: active tool, installed tool

**Off means off**:
The rule that a tool which is turned off runs no code, uses no shortcuts and asks for no permissions.

**Setup step**:
One screen in the onboarding flow: either granting a permission or doing something specific to a tool. A permission step is skipped if the permission is already granted. Several tools can share one step; the Accessibility step is shared.
_Avoid_: wizard page, onboarding screen

**Onboarding**:
The first-run flow. The user picks tools, then goes through the setup steps those tools need, and finishes on an "all set" screen. The "all set" screen lists the shortcuts to know. If onboarding is left partway, it picks up from the same step.

**Mini-flow**:
The setup steps of a single tool, shown when the user turns that tool on after onboarding is already done.

**Cheat sheet**:
The shortcut list on the "all set" screen. A tool chooses which of its menu items appear there.

**Page**:
A section of a tool in the Settings window, reached from the sidebar.

**Parrot**:
The standalone dictation app that came before Sidekick and was moved into it as Dictation. Sidekick imports Parrot's history once and never changes Parrot's own data.

### Dictation

**Dictation**:
The tool for holding Fn, speaking, and letting go. Clean text is then typed wherever the cursor is.

**Pill**:
The small floating indicator shown while the user is dictating.

**Engine**:
The speech-to-text system that turns audio into words. It is either **Whisper** (`small.en`, a one-time download that Dictation and Transcribe share) or **Apple's engine** (the built-in speech recognizer). Both are English only.
_Avoid_: model, recognizer, backend

**Cleanup**:
An optional pass with Apple Intelligence that removes filler words, false starts and repeats. A guard rejects any output that changes the meaning, and the original text is kept instead.
_Avoid_: polish, rewrite, AI edit

### Window Manager

**Window Manager**:
The tool that moves and resizes the focused window. It works with ⌃⌥ shortcuts, or by dragging a window to the edge of the screen. Its set of actions matches Rectangle's default-key actions. It is off by default.

**Action**:
One named move or resize, such as Left Half, Top Right, First Third, Maximize, Center, Restore, Next Display, Larger or Smaller.

**Cycling**:
Pressing the same action again to step through sizes. A half goes from ½ to ⅔ to ⅓. A third goes from first to center to last.

**Restore**:
Putting a window back to the frame it had before Sidekick first moved it.

**Snap area**:
A region at a screen edge or corner. Dropping a dragged window there applies an action. Edges that two displays share have no snap areas.
_Avoid_: snap zone, hot zone

**Preview**:
The outline that appears while a window is dragged over a snap area. Only the preview animates; windows jump to their place instantly.

### Volume Mixer

**Volume Mixer**:
The tool that sets each app's volume from a speaker icon in the menu bar. It remembers each app's level and mute state.
_Avoid_: mixer panel, EQ

**App volume**:
The level (0–100%) and mute state saved for one app, identified by its bundle ID.

**Untouched app**:
An app at 100% that isn't muted. Sidekick never taps an untouched app.

**Tap**:
Sidekick's hook into one app's audio, used to change its volume. Making a tap moves that app's audio to the default output device.
_Avoid_: hook, filter, virtual device

**Web content**:
A single row for audio that comes from WebKit (Safari and every other WebKit app). macOS doesn't say which app WebKit audio belongs to, so it can't be split per app.

**Plays to another device**:
The state of an app whose audio goes to an output device that isn't the default. Sidekick doesn't tap that app, so it can't change its volume.

**Audio capture permission**:
The macOS privacy permission that taps require. If the permission is missing, a muting tap silences the app instead of failing, so Sidekick checks that the permission is really granted before it makes one.

### Brightness

**Brightness**:
The tool that sets each display's brightness from a sun icon in the menu bar and with F1/F2. On a built-in XDR screen it can go past 100%. It is off by default.
_Avoid_: ProDisplay, Brightness Boost, display manager

**Boost**:
Built-in XDR brightness above 100%, using the panel's HDR headroom. It is the top part of the built-in display's brightness scale, not a separate switch.
_Avoid_: XDR mode, HDR mode, extended brightness

**Boost limit**:
The highest Boost level the user allows (120–200%, 160% by default). It is also never more than the panel can actually show.

**Safety stop**:
Dropping the Boost back to 100% because the Mac is too hot or its battery is low. The Boost stays down until the user raises it again.

**Target display**:
The display under the mouse pointer when F1/F2 is pressed. Brightness keys always act on it.

**Brightness keys**:
Brightness's takeover of F1/F2 (on by default, needs Accessibility). They step the target display in macOS's 16 steps, then 8 more through the Boost on the built-in XDR screen, and show the indicator.

**Can't change**:
The state of a display whose brightness Sidekick can't set, by either DisplayServices or DDC. The display still has a row in the menu, but it is greyed out.

**Control**:
How Sidekick sets one display's brightness, chosen when the display connects: DisplayServices first, then DDC only if the monitor gives a valid reply, otherwise Can't change. The built-in screen never uses DDC; without DisplayServices it gets the Boost-only fallback. A display whose set starts failing moves down this list. External levels are read from the monitor and never saved.
_Avoid_: backend, driver

**Fallback**:
What Brightness does when DisplayServices is missing or broken on the built-in screen (ADR 0014). macOS keeps 0–100% and F1/F2; on an XDR screen Sidekick's slider covers only the Boost, a multiplier on whatever brightness macOS is at. Settings shows "macOS changed; brightness below 100% is handled by macOS." A built-in screen that's only late at login leaves the fallback when DisplayServices answers.
_Avoid_: degraded mode, safe mode

**Off (built-in display)**:
The built-in display while the lid is closed. Its row stays in the menu, greyed out, and says "Built-in display is off". Closing the lid removes the Boost.

### Shared

**Indicator**:
The small on-screen level display shown when Sidekick handles a brightness or volume key. It replaces macOS's own pop-up for those keys.
_Avoid_: OSD, HUD, toast

**Volume keys**:
Volume Mixer's optional takeover of F10–F12 for the default output device's system volume, shown with the indicator.

### Transcribe

**Transcribe**:
The tool that turns dropped audio and video files into timestamped transcripts on the Mac.
_Avoid_: transcription tool, file dictation

**Transcript**:
The saved text for one file: a title, a list of paragraphs, and the cleaned text if cleanup ran. It is kept until the user deletes it.

**Paragraph**:
A run of speech that starts with a timestamp (`[mm:ss]`, or `[h:mm:ss]` past an hour). A new paragraph starts after a pause of more than about 1.5 seconds, or after about 120 words.

**Queue**:
The files waiting to be transcribed. They are done one at a time, in the order they were dropped.

**Item status**:
Where a queued file stands. Each file has exactly one of these at a time:
- **Waiting**: in the queue, not started yet.
- **Transcribing**: being transcribed now, with its progress shown.
- **Done**: finished.
- **Incomplete**: stopped partway, with the text done so far kept. It shows the time it stopped at, such as "stopped at 48:10".
- **Stopped**: the queue ended before this file started.
- **Failed**: couldn't be transcribed. It shows a short reason, such as "File not found".

Incomplete, Stopped and Failed items can be retried.

**Retry**:
Transcribing a file again from the start. When it finishes, it replaces any partial text. It never picks up where the last run stopped.
_Avoid_: resume

**Cancel**:
Removing a Waiting or Transcribing item from the list, along with any text done so far.
