# Transcribe has its own file path and shares the engines with Dictation

Transcribe reads each file through each engine's own file API (WhisperKit's `transcribe` with timestamps, and Apple's `SpeechAnalyzer` on a file). It shares the Whisper download, the engine setup (`SpeechEngines`) and the cleanup step with Dictation, but never runs through Dictation's live path.

Other options considered:
- Sending files through Dictation's live `Transcriber` path. Rejected: it has no timestamps or progress, it holds the whole recording in memory, and changing it risks breaking Dictation.
- Cutting files into 30-second pieces. Rejected: it cuts words at every boundary, and Whisper already splits long audio better on its own.

## Consequences

- Each tool has its own engine setting (`transcriber` for Dictation, `transcribeEngine` for Transcribe). There is still only one Whisper model on disk (`whisperModelPath`).
- Files are read where they are, not copied. If a file has moved by the time its turn comes, the item fails with "File not found".
- English only, and nothing leaves the Mac except the Whisper download, which the user starts.
