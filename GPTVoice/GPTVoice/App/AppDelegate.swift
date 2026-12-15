import os
import UIKit
import UserNotifications

extension Notification.Name {
    /// Asks the voice assistant to start, for example from the Action Button.
    static let activateVoice = Notification.Name("activateVoice")

    /// Asks the voice assistant to stop.
    static let deactivateVoice = Notification.Name("deactivateVoice")
}

/// Handles the app's lifecycle and the Action Button integration.
class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        AudioService.shared.configureAudioSession()
        registerForNotifications(application)
        return true
    }

    func application(
        _: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if let shortcutItem = options.shortcutItem {
            LaunchAction.handle(shortcutItem)
        }
        if let url = options.urlContexts.first?.url {
            LaunchAction.handle(url)
        }

        let config = UISceneConfiguration(
            name: "Default Configuration",
            sessionRole: connectingSceneSession.role
        )
        config.delegateClass = SceneDelegate.self
        return config
    }

    func application(
        _: UIApplication,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(LaunchAction.handle(shortcutItem))
    }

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

/// Handles the scene's lifecycle.
class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(
        _: UIScene,
        willConnectTo _: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        if let shortcutItem = connectionOptions.shortcutItem {
            LaunchAction.handle(shortcutItem)
        }
    }

    func windowScene(
        _: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(LaunchAction.handle(shortcutItem))
    }

    func sceneDidBecomeActive(_: UIScene) {
        AudioService.shared.activateAudioSession()
    }
}

/// The home screen quick action and the `gptvoice://activate` link, which both start the
/// assistant.
enum LaunchAction {
    /// The quick action's type in Info.plist, and the type the Action Button shortcut uses.
    private static let shortcutTypes: Set<String> = ["com.gptvoice.activate", "VoiceActivateAction"]

    /// Starts the assistant if `shortcutItem` is the app's quick action.
    /// - Returns: Whether the shortcut was the app's.
    @discardableResult
    static func handle(_ shortcutItem: UIApplicationShortcutItem) -> Bool {
        guard shortcutTypes.contains(shortcutItem.type) else { return false }
        activate()
        return true
    }

    /// Starts the assistant if `url` is `gptvoice://activate`.
    static func handle(_ url: URL) {
        guard url.scheme == "gptvoice", url.host == "activate" else { return }
        activate()
    }

    private static func activate() {
        Logger.app.info("Launched to start the assistant")
        DispatchQueue.main.async {
            AppState.shared.activateVoiceAssistant()
        }
    }
}
