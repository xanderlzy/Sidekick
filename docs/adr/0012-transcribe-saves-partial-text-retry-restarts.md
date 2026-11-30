# Transcribe saves text as it goes, and Retry starts over

Each transcript's text is saved as it's produced, so quitting, turning the tool off, or an engine error never loses finished text. The item shows as Incomplete, and the partial text can be read and exported. Nothing restarts on its own at launch, so an hour-long job never starts without the user asking. Retry transcribes the whole file again from the start and replaces the partial text when it finishes. It never resumes from where the last run stopped. Cancel, unlike stopping, deletes the item and its text.

The cleanup setting is taken when a file is added to the queue, so changing it later doesn't affect files already waiting.
