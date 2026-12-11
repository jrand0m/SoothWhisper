# Changelog

Each release opens with a short "What's new" summary, followed by the details. Downloads and checksums are on each release's GitHub page.

## v1.1.0

### What's new

- Transcription no longer stops when your Mac would normally go to sleep: long recordings finish.
- You can see how long each file has been transcribing, and the Dock icon bounces when the whole queue is done.
- Fewer garbled "Вот. Вот. Вот." runs: repeated filler loops in the text are collapsed.
- An About window and a Settings window (optional Hugging Face token for model downloads).
- Downloads are more forgiving: a dropped connection keeps the files that arrived, and a clear "Retry", "Try smaller model" or "Cancel" is offered.
- A new runic-stone app icon.

### Details

- The app asks macOS to keep the system awake while a file is being transcribed.
- Elapsed time is shown next to the progress of the file being processed; the Dock icon requests attention when the queue drains while the app is in the background.
- Words repeated four or more times in a row (single words or phrases up to four words) are cut back to two before speakers are assigned.
- Model downloads are verified against the model's file list; only missing files are fetched again.
- The version shown in About and Finder matches the release tag.
- Release downloads now come with a `SHA256SUMS` file.

## v1.0.0

### What's new

- Drop audio or video files in, pick the number of speakers and the language, and get a Markdown transcript with speaker labels.
- Everything runs on your Mac; nothing is uploaded.

### Details

- Whisper large-v3 (turbo) through Core ML, with on-device speaker separation.
- Models download on first run, with resume and automatic retry.
