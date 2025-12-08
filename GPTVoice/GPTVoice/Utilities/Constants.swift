import Foundation

/// App-wide constants and configuration values.
enum Constants {

    // MARK: - API Configuration

    enum API {
        /// Default backend URL for development
        static let defaultBackendURL = "http://localhost:8000"

        /// OpenAI Realtime API URL
        static let openAIRealtimeURL = "https://api.openai.com/v1/realtime"

        /// Default model for Realtime API
        static let defaultModel = "gpt-4o-realtime-preview-2024-12-17"

        /// Token refresh buffer (seconds before expiry to refresh)
        static let tokenRefreshBuffer: TimeInterval = 10
    }

    // MARK: - Voice Options

    enum Voice {
        static let alloy = "alloy"
        static let echo = "echo"
        static let fable = "fable"
        static let onyx = "onyx"
        static let nova = "nova"
        static let shimmer = "shimmer"

        static let all = [alloy, echo, fable, onyx, nova, shimmer]
        static let `default` = alloy
    }

    // MARK: - VAD Configuration

    enum VAD {
        /// Voice activity detection threshold (0.0 - 1.0)
        static let threshold: Float = 0.5

        /// Padding before speech starts (milliseconds)
        static let prefixPaddingMs: Int = 300

        /// Duration of silence to end turn (milliseconds)
        static let silenceDurationMs: Int = 500
    }

    // MARK: - Audio Configuration

    enum Audio {
        /// Preferred sample rate for audio session
        static let sampleRate: Double = 48000

        /// Preferred buffer duration (seconds)
        static let bufferDuration: TimeInterval = 0.005
    }

    // MARK: - Reconnection

    enum Reconnection {
        /// Maximum number of reconnection attempts
        static let maxAttempts = 3

        /// Base delay between reconnection attempts (seconds)
        static let baseDelay: TimeInterval = 2

        /// Maximum delay between reconnection attempts (seconds)
        static let maxDelay: TimeInterval = 30
    }

    // MARK: - UserDefaults Keys

    enum UserDefaultsKeys {
        static let hasLaunchedBefore = "hasLaunchedBefore"
        static let selectedVoice = "selectedVoice"
        static let customInstructions = "customInstructions"
        static let autoActivateOnLaunch = "autoActivateOnLaunch"
    }

    // MARK: - Notification Names

    enum NotificationNames {
        static let activateVoice = "activateVoice"
        static let deactivateVoice = "deactivateVoice"
    }

    // MARK: - Shortcut Types

    enum ShortcutTypes {
        static let voiceActivate = "com.gptvoice.activate"
        static let voiceActivateAction = "VoiceActivateAction"
    }

    // MARK: - URL Schemes

    enum URLSchemes {
        static let app = "gptvoice"
        static let activate = "gptvoice://activate"
    }
}
