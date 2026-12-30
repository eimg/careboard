import SwiftUI

@main
struct CareBoardApp: App {
    @UIApplicationDelegateAdaptor(CareBoardDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup { CareBoardHome() }
    }
}

final class CareBoardDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        _ = VoiceDownloads.shared
        return true
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        guard identifier == VoiceDownloads.identifier else { completionHandler(); return }
        VoiceDownloads.shared.reconnect(completionHandler)
    }
}
