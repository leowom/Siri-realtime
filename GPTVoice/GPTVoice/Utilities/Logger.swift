import Foundation
import os

/// The app's log categories. Read them in Console.app or with `log stream --predicate
/// 'subsystem == "com.gptvoice.app"'`.
extension Logger {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.gptvoice"

    /// The voice assistant's lifecycle: activation, deactivation, launch shortcuts.
    static let app = Logger(subsystem: subsystem, category: "app")

    /// The audio session: configuration, routing, interruptions.
    static let audio = Logger(subsystem: subsystem, category: "audio")

    /// The WebRTC connection, the Realtime API events and the function calls.
    static let realtime = Logger(subsystem: subsystem, category: "realtime")

    /// Logs a failure: `message`, then the error's description. Both stay readable in release
    /// builds, where interpolated values are redacted by default.
    func error(_ message: String, _ error: Error) {
        self.error("\(message, privacy: .public): \(error.localizedDescription, privacy: .public)")
    }
}
