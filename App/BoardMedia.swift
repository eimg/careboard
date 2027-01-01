import AVFoundation
import ImageIO
import SwiftUI

enum BoardImage {
    /// Re-encode a bounded thumbnail without the original photo's location metadata.
    static func thumbnail(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 768
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.82)
    }
}

extension BoardDocument {
    func checkMedia() throws {
        for choice in pages.flatMap(\.choices) {
            if let photo = choice.photo {
                guard let source = CGImageSourceCreateWithData(photo as CFData, nil),
                      CGImageSourceGetCount(source) == 1,
                      let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                      let w = props[kCGImagePropertyPixelWidth] as? Int, (1...1024).contains(w),
                      let h = props[kCGImagePropertyPixelHeight] as? Int, (1...1024).contains(h),
                      BoardImage.thumbnail(photo) != nil else { throw BoardError.media }
            }
            if let bytes = choice.recording {
                guard let player = try? AVAudioPlayer(data: bytes), player.duration > 0,
                      player.duration < 32 else { throw BoardError.media }
            }
        }
    }
}

struct RecordingControls: View {
    @Binding var recording: Data?
    @State private var capturing = false
    @StateObject private var player = BoardSpeech()

    var body: some View {
        Section {
            if let recording {
                Button {
                    if player.playingClip { player.leaveSource() } else { player.playRecording(recording) }
                } label: {
                    Label(player.playingClip ? "Stop" : "Listen", systemImage: player.playingClip ? "stop.fill" : "play.fill")
                }
                if let error = player.playbackError { Text(error).burmeseLineSpacing(error) }
                Button("Remove recording", role: .destructive) { player.leaveSource(); self.recording = nil }
            }
            Button {
                player.close()
                capturing = true
            } label: {
                Label(recording == nil ? "Record message" : "Replace recording", systemImage: "mic.fill")
            }
        } footer: {
            Text("A recording replaces synthesized speech, including the preview. It travels with this board when you export it.")
        }
        .sheet(isPresented: $capturing) { RecordingSheet(recording: $recording) }
        .onDisappear { player.close() }
    }
}

private struct RecordingSheet: View {
    @Binding var recording: Data?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var recorder: AVAudioRecorder?
    @State private var active = false
    @State private var issue: String?
    @State private var file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".m4a")

    var body: some View {
        VStack(spacing: 22) {
            Image(systemName: "mic.circle.fill").font(.system(size: 70)).foregroundStyle(Color.sayInk)
            if let issue { Text(issue).burmeseLineSpacing(issue) }
            else if let recorder {
                Text(active ? "Recording · Up to 30 seconds" : "Recording finished").font(.headline)
                Button(active ? "Stop and use recording" : "Use recording") {
                    recorder.stop()
                    active = false
                    guard let bytes = try? Data(contentsOf: file),
                          let player = try? AVAudioPlayer(data: bytes), player.duration > 0 else {
                        issue = "No audio was recorded. Cancel and try again."
                        return
                    }
                    recording = bytes
                    dismiss()
                }.buttonStyle(.borderedProminent).tint(.sayFill)
            } else { Text("Waiting for microphone access…") }
            Button("Cancel", role: .cancel) { dismiss() }
        }
        .padding().multilineTextAlignment(.center)
        .task {
            let audio = AVAudioSession.sharedInstance()
            let allowed = await AVCaptureDevice.requestAccess(for: .audio)
            guard !Task.isCancelled else { return }
            guard allowed else { issue = "Allow microphone access in Settings to record a message."; return }
            do {
                try audio.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
                try audio.setActive(true)
                let capture = try AVAudioRecorder(url: file, settings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100,
                    AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64000
                ])
                guard capture.record(forDuration: 30) else { throw BoardError.media }
                recorder = capture
                active = true
                try await Task.sleep(nanoseconds: 30_000_000_000)
                active = false
            } catch is CancellationError {
                return
            } catch { issue = "Could not record audio. Cancel and try again." }
        }
        .onChange(of: phase) { value in
            if value != .active, active { recorder?.stop(); active = false }
        }
        .onDisappear {
            recorder?.stop()
            try? FileManager.default.removeItem(at: file)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
