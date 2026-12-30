# CareBoard

CareBoard is a Burmese communication board for iPhone and iPad. Tap a large tile or use Eye Control on a compatible device. A selection can display a message in large type and speak it aloud. The boards work offline, without an account or keyboard setup.

- **Yes / No** keeps six answers in place for repeated questions. Replay repeats the message without changing the answer count.
- **Quick Talk** includes everyday needs, communication requests and a pain board with optional location and intensity follow-ups.
- **Free Talk** helps build Burmese sentences from guided choices, words and characters. You can also type, edit and undo before speaking.
- **Eye Control** supports all three boards. Choose dwell or blink selection and 1, 2, 4, 6 or 8 choices per page. Navigation has separate controls on the larger grids. Practice is optional. A saved calibration can be reused with the same device position and orientation.

Open **Caregiver settings** to save up to 16 personal phrases, change display and confirmation options, or reopen the last mode on launch. The 108 included Htet Myat clips play immediately. For other text, open **Read Aloud** and download Htet Myat, Shoon, Thazin or Ko Banyar once. A message remains visible even when a voice is unavailable.

CareBoard communicates with people nearby. It cannot page staff or replace a call bell. Eye Control is experimental and may miss or misinterpret a selection. Check the setup with each person and keep another way to communicate available. Review phrases and pronunciations with Burmese speakers and the care team before clinical use.

## Build

Use Xcode 26 on macOS. The deployment target is iOS and iPadOS 16. Run the following from the checkout.

```sh
./Scripts/prepare-reader.sh
open CareBoard.xcodeproj
```

The script fetches the pinned ONNX Runtime 1.24.2 archive from NuGet, verifies its SHA-256 digest and extracts the device and simulator frameworks under `.build/Nara`. Run it again after deleting that folder. The project includes its own speech code, language data and audio. No other app or checkout is required.

Choose the **CareBoard** scheme and an iPhone or iPad simulator. For a device build, select your signing team and a bundle identifier available to that team. Live Eye Control needs a front camera with ARKit face tracking. Setup, editing with the system keyboard, caregiver settings and ending a session use touch or system accessibility controls.

## Test

```sh
swift test
xcrun simctl list devices available
xcodebuild -project CareBoard.xcodeproj -scheme CareBoard \
  -destination 'platform=iOS Simulator,id=<simulator-UDID>' \
  -parallel-testing-enabled NO test
```

Replace the placeholder with an available simulator ID running iOS 17 or later. The core suite covers board state, composition, pronunciation clip matching, gaze filtering and calibration. Run the UI tests on both a compact phone and a landscape iPad. The debug simulator uses touch to exercise gaze actions. Verify tracking, dwell, blink, pause and recovery on compatible hardware.

To include real synthesis in the hosted tests, run the app once on a disposable simulator. Copy [nara-htet-myat-mixed.zip](https://github.com/eimg/mboard/releases/download/voices-v1/nara-htet-myat-mixed.zip) into its Documents folder before running the tests. Find the data container with `xcrun simctl get_app_container <simulator-UDID> com.eimg.careboard data`. The optional test verifies the archive, installs it in temporary storage and renders Burmese audio.

## Regenerate preset audio

The app ships with all 108 clips. After adding a preset, run the following on macOS with Node.js, Xcode and uv installed. Use the same verified Htet Myat archive as the synthesis test.

```sh
uv run --python 3.12 --with numpy==2.2.6 --with onnxruntime==1.24.2 \
  Scripts/prompts.py /path/to/nara-htet-myat-mixed.zip --missing-only
```

Clip names are SHA-256 hashes of the exact UTF-8 messages. Review new audio and remove stale clips before committing.

## Project

The SwiftUI app is in [App](App), board logic and language data in [Core](Core), and offline speech and voice management in [Speech](Speech). CareBoard originated as an [MBoard](https://github.com/eimg/mboard) prototype. It has its own app container. Preferences, calibration, personal phrases and voice installations from the prototype do not transfer automatically.

[Privacy](PRIVACY.md) · [MIT license](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md)
