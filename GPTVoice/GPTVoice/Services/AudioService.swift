import AVFoundation
import Combine

/// Service responsible for managing the iOS audio session.
/// Handles audio routing, interruptions, and configuration for voice chat.
class AudioService: ObservableObject {
    static let shared = AudioService()

    // MARK: - Published Properties

    @Published var isAudioSessionActive = false
    @Published var currentRoute: String = "Unknown"
    @Published var audioLevel: Float = 0.0

    // MARK: - Private Properties

    private let audioSession = AVAudioSession.sharedInstance()
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Initialization

    private init() {
        setupNotifications()
    }

    // MARK: - Audio Session Configuration

    /// Configures the audio session for voice chat.
    /// Call this once during app launch.
    func configureAudioSession() {
        do {
            // Configure for voice chat with speaker output
            try audioSession.setCategory(
                .playAndRecord,
                mode: .voiceChat,
                options: [
                    .defaultToSpeaker,
                    .allowBluetooth,
                    .allowBluetoothA2DP,
                    .mixWithOthers
                ]
            )

            // Set preferred sample rate and buffer duration for low latency
            try audioSession.setPreferredSampleRate(48000)
            try audioSession.setPreferredIOBufferDuration(0.005) // 5ms buffer

            print("[AudioService] Audio session configured successfully")
        } catch {
            print("[AudioService] Failed to configure audio session: \(error)")
        }
    }

    /// Activates the audio session. Call when starting a voice conversation.
    func activateAudioSession() {
        do {
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
            DispatchQueue.main.async {
                self.isAudioSessionActive = true
                self.updateCurrentRoute()
            }
            print("[AudioService] Audio session activated")
        } catch {
            print("[AudioService] Failed to activate audio session: \(error)")
        }
    }

    /// Deactivates the audio session. Call when ending a voice conversation.
    func deactivateAudioSession() {
        do {
            try audioSession.setActive(false, options: .notifyOthersOnDeactivation)
            DispatchQueue.main.async {
                self.isAudioSessionActive = false
            }
            print("[AudioService] Audio session deactivated")
        } catch {
            print("[AudioService] Failed to deactivate audio session: \(error)")
        }
    }

    /// Forces audio output to speaker instead of earpiece.
    func routeToSpeaker() {
        do {
            try audioSession.overrideOutputAudioPort(.speaker)
            updateCurrentRoute()
        } catch {
            print("[AudioService] Failed to route to speaker: \(error)")
        }
    }

    /// Removes speaker override, allowing normal routing.
    func routeToDefault() {
        do {
            try audioSession.overrideOutputAudioPort(.none)
            updateCurrentRoute()
        } catch {
            print("[AudioService] Failed to reset audio route: \(error)")
        }
    }

    // MARK: - Audio Route Information

    /// Returns true if headphones or AirPods are connected.
    var isHeadphonesConnected: Bool {
        let outputs = audioSession.currentRoute.outputs
        return outputs.contains { output in
            [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE].contains(output.portType)
        }
    }

    /// Returns true if audio is currently routing to speaker.
    var isRoutedToSpeaker: Bool {
        audioSession.currentRoute.outputs.contains { $0.portType == .builtInSpeaker }
    }

    // MARK: - Private Methods

    private func setupNotifications() {
        // Listen for audio route changes
        NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .sink { [weak self] notification in
                self?.handleRouteChange(notification)
            }
            .store(in: &cancellables)

        // Listen for interruptions (phone calls, etc.)
        NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .sink { [weak self] notification in
                self?.handleInterruption(notification)
            }
            .store(in: &cancellables)

        // Listen for media services reset
        NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereResetNotification)
            .sink { [weak self] _ in
                self?.handleMediaServicesReset()
            }
            .store(in: &cancellables)
    }

    private func handleRouteChange(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else {
            return
        }

        print("[AudioService] Route changed: \(reason)")

        switch reason {
        case .newDeviceAvailable:
            // New device connected (e.g., headphones)
            updateCurrentRoute()

        case .oldDeviceUnavailable:
            // Device disconnected - route back to speaker
            routeToSpeaker()
            updateCurrentRoute()

        case .categoryChange:
            // Category changed by another app
            configureAudioSession()

        default:
            updateCurrentRoute()
        }
    }

    private func handleInterruption(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }

        switch type {
        case .began:
            // Interruption began (e.g., phone call)
            print("[AudioService] Audio interruption began")
            NotificationCenter.default.post(name: .deactivateVoice, object: nil)

        case .ended:
            // Interruption ended
            print("[AudioService] Audio interruption ended")
            if let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt {
                let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
                if options.contains(.shouldResume) {
                    activateAudioSession()
                }
            }

        @unknown default:
            break
        }
    }

    private func handleMediaServicesReset() {
        print("[AudioService] Media services were reset")
        configureAudioSession()
        if isAudioSessionActive {
            activateAudioSession()
        }
    }

    private func updateCurrentRoute() {
        let outputs = audioSession.currentRoute.outputs
        let routeNames = outputs.map { $0.portName }
        DispatchQueue.main.async {
            self.currentRoute = routeNames.joined(separator: ", ")
        }
    }
}
