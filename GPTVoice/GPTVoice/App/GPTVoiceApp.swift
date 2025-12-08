import SwiftUI

/// Main entry point for the GPT Voice Assistant app.
/// This app provides a voice assistant experience using OpenAI's Realtime API via WebRTC.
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

/// Shared application state for managing global app behavior.
class AppState: ObservableObject {
    static let shared = AppState()

    @Published var shouldActivateOnLaunch = false
    @Published var isFirstLaunch = true

    private init() {
        // Check if this is the first launch
        isFirstLaunch = !UserDefaults.standard.bool(forKey: "hasLaunchedBefore")
        if isFirstLaunch {
            UserDefaults.standard.set(true, forKey: "hasLaunchedBefore")
        }
    }

    func activateVoiceAssistant() {
        shouldActivateOnLaunch = true
        NotificationCenter.default.post(name: .activateVoice, object: nil)
    }
}
