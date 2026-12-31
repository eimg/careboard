# CareBoard privacy

CareBoard works without an account. It has no advertising or analytics SDK.

## Boards and messages

Your saved boards live in the app’s local library and may be included in device backups. Boards contain the text, captions, selected pictures and recordings you add. Changes in the editor are saved when you select Save. Current answers and navigation history stay in memory for the session. The app remembers preferences and the last opened board.

The first library setup copies saved personal phrases from the earlier standalone app into a board. The app removes the legacy preference only after checking that the migrated messages match.

An exported board is an ordinary readable file. Anyone with the file can read its content, view the pictures and play the audio. Check every page before sharing. Deleting a board from the library does not remove exported copies, other people's copies or backups. Displayed messages and audio previews may be seen or heard nearby.

## Pictures and recordings

The system photo picker provides only the selected image. CareBoard creates a smaller copy without the original photo metadata. Recording a choice asks for microphone permission, records up to 30 seconds and uses a temporary local file. The temporary file is removed when the recording screen closes. You can remove or replace the recording in the choice editor. Camera tracking does not use microphone audio.

## Eye Control

Touch use does not need camera permission. Eye Control uses the front camera and ARKit on the device. CareBoard does not store or transmit camera images, face geometry or gaze recordings. It saves calibration coefficients locally in a protected file excluded from backups. Use **Forget calibration** in Eye Control to clear saved profiles. Calibration and device preferences stay out of exported boards. Camera and microphone permissions can be revoked in iOS Settings.

## Speech

CareBoard plays included recordings and synthesizes other Burmese text locally with a downloaded voice. Choosing a voice download contacts GitHub and its file delivery servers. They receive normal connection details, including the IP address and the requested voice archive. No message, personal phrase, recording or eye data is included in that request.
