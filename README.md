# CareBoard

Create, share and use communication boards on iPhone and iPad. A board works offline, through touch or experimental eye input. Anyone can hold the device, read a prompt aloud or point to a choice. There are no accounts or separate roles.

## Try a board

Starter covers show the Burmese name first, with English underneath. Touch and Eye Control use the same titles. Older starter covers update automatically when their original titles and subtitles are intact. Custom names and descriptions stay as you wrote them.

Open **Yes or No** for two large answers. In **Guided Conversation**, selecting No leads to a follow-up question. **Pain & Discomfort** links each location to its own intensity choices. **Everyday Needs**, **Family & Comfort** and **Picture Board** offer other starting points. All six are [ordinary editable files](Core/Boards).

- **Touch** a choice to display its message, follow a link or do both. Repeat or clear a displayed message without leaving the board.
- **Eye Control** opens from the eye icon on the library or any board. Position a compatible device securely, calibrate with the person who will use it, and try the silent practice. Choose dwell or long blink and 1, 2, 4, 6 or 8 choices per screen. Recalibrate after moving the device or switching users. Return to Touch to continue on the same page.
- **Manage → Settings** controls speech, optional confirmation, captions, larger tiles, keeping the screen awake and opening the last board at launch. When confirmation and sound are enabled, people nearby can hear a preview before the user confirms or cancels. Mute speech for silent use.
- **Audio** uses a personal recording first, then one of 108 included Burmese clips for matching text. For custom Burmese speech, download a voice once under Manage → Settings → Read Aloud. Text remains visible without a voice. Record a choice in any language.

CareBoard communicates with people nearby. It cannot page staff or replace a call bell. Eye Control can miss or misinterpret a selection. Check the setup with each person and keep another way to communicate available. Review wording, audio and links before use. A selection by itself does not establish consent.

## Going back

**‹ နောက်သို့** (Back) takes one step back. On touch screens it stays at the upper left while a board is open. Eye Control uses the same label and behavior.

- During confirmation, Back cancels the pending choice and keeps the last delivered answer.
- On a linked page, Back restores the previous page and the group of choices you were viewing. When you change layouts, Back finds the group containing the original link or board cover.
- On the first page, Back returns to the library, or to the editor if you are previewing. The library has no Back button.
- **Previous** and **Next** browse groups of choices on the same page. To skip several levels, open **Controls** on a linked page and choose **Boards** for the library or **Start page** for the beginning of the current board. Preview stays separate from the library.

## Navigate with your eyes

After setup, use the same dwell or blink selection on board covers, choices and controls. Switch boards without stopping the camera. Each board opens at its start page. Returning to the library clears the latest answer and restores the library page.

- Choose **Controls** at lower left. In the one-choice layout, select Next on the right to reach Controls after every two choices or at the end. Use **Return** to leave Controls.
- On a board, **နောက်သို့** is the first item in **Controls**. The six- and eight-choice layouts also have a Back shortcut in the bottom center. During confirmation, choose Back on the left or confirm on the right. **Next** cycles to the first group at the end.
- To hear the last message, enable sound and choose **Repeat**. **Clear** removes it. Toggle sound or captions without leaving the board.
- **Pause** leaves the camera on and removes all gaze targets except **Resume** at the lower right. Resume restores the current page. To turn the camera off, tap **Stop camera** or **Touch**. Camera interruptions, device rotation or prolonged loss of tracking can require setup again.
- Switch to **Touch** and return to the library to open **Manage**. The built-in gaze targets cannot edit, delete, import or export documents.

## Make a board

1. In the library, tap **Manage**. Select **Create board** or use a board’s ellipsis menu to duplicate and edit it. Enter a name. Under **Library cover**, choose a color and optionally add a short description or show artwork.
2. New pages start with large text. Set **Card style** to **Text + Picture** or **Picture** to show symbols or photos. Add a choice and choose **Card color**. Every choice needs a label for VoiceOver, even on picture pages. You can also add a caption, longer message or recording.
3. For a follow-up, use **Page options → Add page**. Fill in the new page, switch back with the page picker, and link a choice to it. Select **Open page** for silent navigation or **Message and open page** to communicate first. Every page must be reachable from the start page.
4. Use Edit in the choices section to reorder or delete items. Preview the board, then save. Changes stay in the editor until saved.

Use **Export** in the board menu to save a self-contained [`.careboard` document](FORMAT.md) to Files. The file includes cover details, page styles, card colors, photos, personal text and recordings. Each import creates a new copy. Switching to Text keeps any photos in the file. Review private content before sharing.

## Card appearance

Myanmar text has extra space between lines and above and below the text. The spacing scales with the font and the device’s Dynamic Type setting. English-only text uses standard spacing.

**Manage → Settings → Card colors** applies to touch and Eye Control on this device. **Soft colors** uses the board’s colors. **Iris only** keeps Iris cards and makes the other cards neutral. **High contrast** uses strongly contrasting faces and outlines. Changing this setting leaves saved boards intact.

A chevron opens a page. A bent arrow indicates a message followed by a page change. Amber marks a delivered message, and a checkmark identifies its card while visible. Eye Control uses a separate focus outline and progress ring.

When you open the library, original starter boards also get the new text layout and colors wherever they still use the old defaults. Pages with personal photos or custom symbols keep their artwork, as do the pain location page and Picture Board. Your edits, page order and explicit appearance choices stay in place. Deleted boards stay deleted. Imported, duplicated and personal boards keep their own designs.

Opening the library leaves the stored files untouched. Saving or exporting a board includes its updated appearance. To change a page back to an illustrated layout, choose **Manage → Edit → Card style → Text + Picture**.

Existing standalone CareBoard personal phrases migrate to **My phrases** at first launch. Speech, captions, confirmation, tile size and calibration preferences are retained. The former Quick Talk, Free Talk and mode picker are no longer separate screens.

## Build

Use Xcode 26 on macOS. The deployment target is iOS and iPadOS 16. Run the following from the checkout.

```sh
./Scripts/prepare-reader.sh
open CareBoard.xcodeproj
```

The script fetches the pinned ONNX Runtime 1.24.2 archive from NuGet, verifies its SHA-256 digest and extracts the device and simulator frameworks under `.build/Nara`. Run it again after deleting that folder. The project includes its own speech code, language data and audio. No other app or checkout is required.

Choose the **CareBoard** scheme and an iPhone or iPad simulator. For a device build, select your signing team and a bundle identifier available to that team. Live Eye Control needs a front camera with ARKit face tracking. Setup, board editing, settings and ending a session use touch or system accessibility controls.

## Test

```sh
swift test
xcrun simctl list devices available
xcodebuild -project CareBoard.xcodeproj -scheme CareBoard \
  -destination 'platform=iOS Simulator,id=<simulator-UDID>' \
  -parallel-testing-enabled NO test
```

Replace the placeholder with an available simulator ID running iOS 17 or later. The core suite covers document validation, persistence, migration, selection and navigation, gaze pagination, calibration and bundled speech clips. Run the UI tests on both a compact phone and a landscape iPad. The debug simulator uses touch to exercise gaze actions. Verify tracking, dwell, blink, pause and recovery on compatible hardware.

To include real synthesis in the hosted tests, run the app once on a disposable simulator. Copy [nara-htet-myat-mixed.zip](https://github.com/eimg/mboard/releases/download/voices-v1/nara-htet-myat-mixed.zip) into its Documents folder before running the tests. Find the data container with `xcrun simctl get_app_container <simulator-UDID> com.eimg.careboard data`. The optional test verifies the archive, installs it in temporary storage and renders Burmese audio.

## Regenerate preset audio

The app ships with all 108 clips. After adding a preset, run the following on macOS with Node.js, Xcode and uv installed. Use the same verified Htet Myat archive as the synthesis test.

```sh
uv run --python 3.12 --with numpy==2.2.6 --with onnxruntime==1.24.2 \
  Scripts/prompts.py /path/to/nara-htet-myat-mixed.zip --missing-only
```

Clip names are SHA-256 hashes of the exact UTF-8 messages. Review new audio and remove stale clips before committing.

## Project

The shared document and session types are in [BoardDocument.swift](Core/BoardDocument.swift). The SwiftUI app is in [App](App), board logic and language data in [Core](Core), and offline speech and voice management in [Speech](Speech). CareBoard originated as an [MBoard](https://github.com/eimg/mboard) prototype. It has its own app container. Preferences, calibration, personal phrases and voice installations from the prototype do not transfer automatically.

[Privacy](PRIVACY.md) · [MIT license](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md)
