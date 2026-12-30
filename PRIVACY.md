# CareBoard privacy

CareBoard works without an account. It has no advertising or analytics SDK. It does not request microphone access.

## Messages

Current answers, counters and unfinished messages stay in memory. Closing a session stops playback and tracking and discards the session. Preferences and phrases you explicitly save are stored in the app’s own settings. You can edit or remove saved phrases in Caregiver settings. Device backups may include these settings. Check saved phrases before sharing a device.

## Eye Control

Touch use does not need camera permission. Eye Control uses the front camera and ARKit on the device. CareBoard does not store or transmit camera images, face geometry or gaze recordings. It saves calibration coefficients locally in a protected file excluded from backups. Use **Forget calibration** in Eye Control to clear saved profiles. You can revoke camera permission in iOS Settings.

## Speech

The app plays included recordings and synthesizes other text locally with a downloaded voice. It does not send messages to a speech service. Choosing a voice download contacts GitHub and its file delivery servers. They receive normal connection details, including the IP address and the requested voice archive. No message, personal phrase or eye data is included in that request.
