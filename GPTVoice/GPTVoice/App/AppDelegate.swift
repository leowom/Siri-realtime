import UIKit

/// Notification names for app-wide events.
extension Notification.Name {
    /// Posted when voice assistant should be activated (e.g., from Action Button).
    static let activateVoice = Notification.Name("activateVoice")

    /// Posted when voice assistant should be deactivated.
    static let deactivateVoice = Notification.Name("deactivateVoice")
}

/// AppDelegate handles application lifecycle events and Action Button integration.
class AppDelegate: NSObject, UIApplicationDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Configure audio session for voice chat
        AudioService.shared.configureAudioSession()

        // Register for remote notifications if needed
        registerForNotifications(application)

        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        // Check if launched from Action Button shortcut
        if let shortcutItem = options.shortcutItem {
            handleShortcut(shortcutItem)
        }

        // Check if launched from URL scheme
        if let urlContext = options.urlContexts.first {
            handleURL(urlContext.url)
        }

        let config = UISceneConfiguration(
            name: "Default Configuration",
            sessionRole: connectingSceneSession.role
        )
        config.delegateClass = SceneDelegate.self
        return config
    }

    // MARK: - Shortcut Handling

    func application(
        _ application: UIApplication,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let handled = handleShortcut(shortcutItem)
        completionHandler(handled)
    }

    @discardableResult
    private func handleShortcut(_ shortcutItem: UIApplicationShortcutItem) -> Bool {
        switch shortcutItem.type {
        case "com.gptvoice.activate", "VoiceActivateAction":
            // Activate voice assistant
            DispatchQueue.main.async {
                AppState.shared.activateVoiceAssistant()
            }
            return true
        default:
            return false
        }
    }

    // MARK: - URL Handling

    private func handleURL(_ url: URL) {
        // Handle gptvoice:// URL scheme
        guard url.scheme == "gptvoice" else { return }

        switch url.host {
        case "activate":
            DispatchQueue.main.async {
                AppState.shared.activateVoiceAssistant()
            }
        default:
            break
        }
    }

    // MARK: - Notifications

    private func registerForNotifications(_ application: UIApplication) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            if granted {
                DispatchQueue.main.async {
                    application.registerForRemoteNotifications()
                }
            }
        }
    }
}

/// SceneDelegate handles scene lifecycle events.
class SceneDelegate: NSObject, UIWindowSceneDelegate {

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        // Handle any pending shortcuts
        if let shortcutItem = connectionOptions.shortcutItem {
            handleShortcut(shortcutItem)
        }
    }

    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let handled = handleShortcut(shortcutItem)
        completionHandler(handled)
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        // Resume audio session when app becomes active
        AudioService.shared.activateAudioSession()
    }

    func sceneWillResignActive(_ scene: UIScene) {
        // Audio continues in background if needed
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        // Optionally disconnect to save battery
        // RealtimeService.shared.disconnect()
    }

    @discardableResult
    private func handleShortcut(_ shortcutItem: UIApplicationShortcutItem) -> Bool {
        switch shortcutItem.type {
        case "com.gptvoice.activate", "VoiceActivateAction":
            DispatchQueue.main.async {
                AppState.shared.activateVoiceAssistant()
            }
            return true
        default:
            return false
        }
    }
}
