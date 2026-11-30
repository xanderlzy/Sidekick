# Dictation silently uses Apple's engine while Transcribe is using Whisper

Whisper `small.en` uses several hundred MB, so two Whisper jobs must never run at once. A dictation must also never wait behind an hour-long lecture. So while Transcribe is using Whisper, a dictation set to Whisper uses Apple's engine instead, without telling the user. It goes back to Whisper when the job finishes. The cost is that accuracy can drop slightly while Transcribe is busy, which was judged better than waiting or using twice the memory.
