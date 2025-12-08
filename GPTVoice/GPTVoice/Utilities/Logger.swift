import Foundation
import os.log

/// Centralized logging utility for the app.
/// Uses os.log for efficient, privacy-aware logging.
enum Logger {

    // MARK: - Log Categories

    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.gptvoice"

    private static let general = OSLog(subsystem: subsystem, category: "general")
    private static let network = OSLog(subsystem: subsystem, category: "network")
    private static let webrtc = OSLog(subsystem: subsystem, category: "webrtc")
    private static let audio = OSLog(subsystem: subsystem, category: "audio")
    private static let ui = OSLog(subsystem: subsystem, category: "ui")

    // MARK: - Log Categories Enum

    enum Category {
        case general
        case network
        case webrtc
        case audio
        case ui

        var osLog: OSLog {
            switch self {
            case .general: return Logger.general
            case .network: return Logger.network
            case .webrtc: return Logger.webrtc
            case .audio: return Logger.audio
            case .ui: return Logger.ui
            }
        }
    }

    // MARK: - Logging Methods

    /// Log debug information (only in DEBUG builds).
    static func debug(_ message: String, category: Category = .general) {
        #if DEBUG
        os_log(.debug, log: category.osLog, "%{public}@", message)
        #endif
    }

    /// Log general information.
    static func info(_ message: String, category: Category = .general) {
        os_log(.info, log: category.osLog, "%{public}@", message)
    }

    /// Log warnings.
    static func warning(_ message: String, category: Category = .general) {
        os_log(.default, log: category.osLog, "⚠️ %{public}@", message)
    }

    /// Log errors.
    static func error(_ message: String, category: Category = .general) {
        os_log(.error, log: category.osLog, "❌ %{public}@", message)
    }

    /// Log faults (critical errors).
    static func fault(_ message: String, category: Category = .general) {
        os_log(.fault, log: category.osLog, "🔥 %{public}@", message)
    }

    // MARK: - Convenience Methods

    /// Log network request.
    static func networkRequest(_ url: String, method: String = "GET") {
        debug("[\(method)] \(url)", category: .network)
    }

    /// Log network response.
    static func networkResponse(_ url: String, statusCode: Int) {
        let emoji = (200...299).contains(statusCode) ? "✅" : "❌"
        debug("\(emoji) [\(statusCode)] \(url)", category: .network)
    }

    /// Log WebRTC event.
    static func webrtcEvent(_ event: String) {
        debug("[WebRTC] \(event)", category: .webrtc)
    }

    /// Log audio event.
    static func audioEvent(_ event: String) {
        debug("[Audio] \(event)", category: .audio)
    }

    // MARK: - Performance Logging

    /// Measure and log execution time of a closure.
    @discardableResult
    static func measure<T>(_ label: String, category: Category = .general, block: () throws -> T) rethrows -> T {
        let start = CFAbsoluteTimeGetCurrent()
        let result = try block()
        let duration = CFAbsoluteTimeGetCurrent() - start
        debug("[\(label)] completed in \(String(format: "%.3f", duration * 1000))ms", category: category)
        return result
    }

    /// Measure and log execution time of an async closure.
    @discardableResult
    static func measureAsync<T>(_ label: String, category: Category = .general, block: () async throws -> T) async rethrows -> T {
        let start = CFAbsoluteTimeGetCurrent()
        let result = try await block()
        let duration = CFAbsoluteTimeGetCurrent() - start
        debug("[\(label)] completed in \(String(format: "%.3f", duration * 1000))ms", category: category)
        return result
    }
}
