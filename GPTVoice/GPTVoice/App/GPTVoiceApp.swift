import SwiftUI

/// A voice assistant that talks to OpenAI's Realtime API over WebRTC.
@main
struct GPTVoiceApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var appState = AppState.shared

    var body: some Scene {
        WindowGroup {
            VoiceAssistantView()
                .environmentObject(appState)
                .preferredColorScheme(.dark)
        }
    }
}

/// App-wide state: whether a shortcut or a link asked to start the assistant.
class AppState: ObservableObject {
    static let shared = AppState()

    @Published var shouldActivateOnLaunch = false

    private init() {}

    func activateVoiceAssistant() {
        shouldActivateOnLaunch = true
        NotificationCenter.default.post(name: .activateVoice, object: nil)
    }
}
