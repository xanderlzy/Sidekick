# Apps that play to another output device are not tapped

Tapping a process moves its audio to the default output. An app that was deliberately sending audio somewhere else, such as a DAW to an interface or a call app to a headset, would be moved without warning. So Sidekick only taps an app if its output device list is empty or is exactly the default device. Otherwise the row says "Plays to another device" and can't be adjusted.
