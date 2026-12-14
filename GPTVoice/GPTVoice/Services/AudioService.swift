import AVFoundation
import Combine
import os

/// Manages the iOS audio session for a voice chat.
/// Every call that can block runs on a background queue, so the UI never freezes.
class AudioService: ObservableObject {
    static let shared = AudioService()

    @Published var isAudioSessionActive = false

    private let audioSession = AVAudioSession.sharedInstance()
    private var cancellables = Set<AnyCancellable>()
    private let audioQueue = DispatchQueue(label: "com.gptvoice.audio", qos: .userInitiated)

    private init() {
        setupNotifications()
    }

    // MARK: - Audio Session

    /// Configures the audio session for a voice chat on the speaker or a headset.
    func configureAudioSession() {
        audioQueue.async { [weak self] in
            guard let self else { return }
            do {
                try audioSession.setCategory(
                    .playAndRecord,
                    mode: .voiceChat,
                    options: [
                        .defaultToSpeaker,
                        .allowBluetoothHFP,
                        .allowBluetoothA2DP,
                        .mixWithOthers,
                    ]
                )
                try audioSession.setPreferredSampleRate(48000)
                try audioSession.setPreferredIOBufferDuration(0.005)
                Logger.audio.debug("Audio session configured")
            } catch {
                Logger.audio.error("Failed to configure the audio session", error)
            }
        }
    }

    func activateAudioSession() {
        audioQueue.async { [weak self] in
            guard let self else { return }
            do {
                try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
                DispatchQueue.main.async {
                    self.isAudioSessionActive = true
                }
                Logger.audio.debug("Audio session activated")
            } catch {
                Logger.audio.error("Failed to activate the audio session", error)
            }
        }
    }

    func deactivateAudioSession() {
        audioQueue.async { [weak self] in
            guard let self else { return }
            do {
                try audioSession.setActive(false, options: .notifyOthersOnDeactivation)
                DispatchQueue.main.async {
                    self.isAudioSessionActive = false
                }
                Logger.audio.debug("Audio session deactivated")
            } catch {
                Logger.audio.error("Failed to deactivate the audio session", error)
            }
        }
    }

    /// Sends the audio to the speaker instead of the earpiece.
    func routeToSpeaker() {
        audioQueue.async { [weak self] in
            do {
                try self?.audioSession.overrideOutputAudioPort(.speaker)
            } catch {
                Logger.audio.error("Failed to route to the speaker", error)
            }
        }
    }

    // MARK: - Notifications

    private func setupNotifications() {
        NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .sink { [weak self] notification in
                self?.handleRouteChange(notification)
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .sink { [weak self] notification in
                self?.handleInterruption(notification)
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereResetNotification)
            .sink { [weak self] _ in
                self?.handleMediaServicesReset()
            }
            .store(in: &cancellables)
    }

    private func handleRouteChange(_ notification: Notification) {
        guard let reasonValue = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue)
        else {
            return
        }

        Logger.audio.debug("Route changed, reason \(reason.rawValue)")

        switch reason {
        case .oldDeviceUnavailable:
            // A headset was unplugged: keep the conversation on the speaker.
            routeToSpeaker()
        case .categoryChange:
            configureAudioSession()
        default:
            break
        }
    }

    private func handleInterruption(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue)
        else {
            return
        }

        switch type {
        case .began:
            Logger.audio.info("Audio interruption began")
            NotificationCenter.default.post(name: .deactivateVoice, object: nil)

        case .ended:
            Logger.audio.info("Audio interruption ended")
            let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            if AVAudioSession.InterruptionOptions(rawValue: optionsValue).contains(.shouldResume) {
                activateAudioSession()
            }

        @unknown default:
            break
        }
    }

    private func handleMediaServicesReset() {
        Logger.audio.info("Media services were reset")
        configureAudioSession()
        if isAudioSessionActive {
            activateAudioSession()
        }
    }
}
