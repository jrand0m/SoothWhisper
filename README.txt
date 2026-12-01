SOOTHWHISPER
============
A simple Mac app that does one thing, and does it well: it transcribes.

  - Free. Always. No payments, no paywalls, no accounts, no ads.
  - Private. Everything runs on your Mac. Your audio never leaves it.
  - Drop audio or video files on the window, get a text file with speaker labels.

REQUIREMENTS
  A Mac with Apple Silicon (M1 or newer), macOS 14 or later.

INSTALL
  1. Download SoothWhisper.zip from the Releases page and unzip it.
  2. Move SoothWhisper.app to Applications.
  3. The app is not notarized. First launch: right-click it, choose Open, then Open again.
     (If macOS still refuses: run  xattr -dr com.apple.quarantine /Applications/SoothWhisper.app )

USE
  1. Open the app. The first time, it downloads the speech models (about 0.7 GB).
     If your internet drops it retries by itself; there is also a Retry button.
  2. Drag audio or video files onto the window (m4a, mp3, wav, mov, mp4, qta, ...).
  3. Optional: choose the number of speakers (default Auto) and the language
     (default Auto-detect; pick your language for noisy recordings).
  4. A Markdown file appears next to each source file:

       **[00:12:05] Speaker 2:** text of what they said

SETTINGS
  SoothWhisper > Settings (Cmd+,) has no everyday settings. Under "Advanced" you can enter an
  optional Hugging Face token (stored in your Keychain) if model downloads are rate-limited.

BUILD FROM SOURCE
  Needs Xcode. Then:  just app build   (or: swift build -c release && scripts/bundle.sh)
  Tests:              just app test

MORE FREE SOFTWARE
  github.nd0.me

CREDITS
  SoothWhisper by Mykhaylo Stetsyshyn (github.com/jrand0m, github.nd0.me).
  Uses WhisperKit and SpeakerKit by Argmax (MIT), OpenAI Whisper models and
  pyannote speaker models, downloaded on first run from Hugging Face.

LICENSE
  PolyForm Noncommercial 1.0.0 (see LICENSE). Free for personal, educational and
  other non-commercial use. Commercial use is not permitted. Keep the author's
  name in any copy or fork.
