import Foundation
import Combine
import UIKit

/// ViewModel for the Voice Assistant interface.
/// Manages connection state, transcripts, and user interactions.
@MainActor
class VoiceAssistantViewModel: ObservableObject {

    // MARK: - Published Properties

    @Published var isActive = false
    @Published var connectionState: RealtimeService.ConnectionState = .disconnected
    @Published var isListening = false
    @Published var isSpeaking = false
    @Published var userTranscript = ""
    @Published var assistantTranscript = ""
    @Published var audioLevel: Float = 0.0
    @Published var errorMessage: String?
    @Published var showError = false

    // Settings
    @Published var selectedVoice: String = "alloy"
    @Published var customInstructions: String = ""

    // MARK: - Available Voices

    let availableVoices = ["alloy", "echo", "fable", "onyx", "nova", "shimmer"]

    // MARK: - Private Properties

    // Lazy access to services - don't initialize until needed
    private var realtimeService: RealtimeService { RealtimeService.shared }
    private var audioService: AudioService { AudioService.shared }
    private var cancellables = Set<AnyCancellable>()
    private var bindingsSetup = false

    // MARK: - Initialization

    init() {
        // Only load lightweight settings synchronously
        loadSettings()
        setupNotifications()
        // Defer bindings setup to first activation
    }

    // MARK: - Public Methods

    /// Activates the voice assistant and establishes connection.
    func activate() {
        guard !isActive else { return }

        print("[ViewModel] Activating voice assistant")
        isActive = true

        // Setup bindings on first activation (lazy)
        if !bindingsSetup {
            setupBindings()
            bindingsSetup = true
        }

        // Keep screen awake during conversation
        UIApplication.shared.isIdleTimerDisabled = true

        // Activate audio session (non-blocking)
        audioService.activateAudioSession()

        // Connect to Realtime API (non-blocking)
        realtimeService.connect(
            voice: selectedVoice,
            instructions: customInstructions.isEmpty ? nil : customInstructions
        )

        HapticManager.shared.impact(style: .medium)
    }

    /// Deactivates the voice assistant and disconnects.
    func deactivate() {
        guard isActive else { return }

        print("[ViewModel] Deactivating voice assistant")
        isActive = false

        // Allow screen to sleep
        UIApplication.shared.isIdleTimerDisabled = false

        // Disconnect from Realtime API
        realtimeService.disconnect()

        // Deactivate audio session
        audioService.deactivateAudioSession()

        // Clear transcripts
        userTranscript = ""
        assistantTranscript = ""

        HapticManager.shared.impact(style: .light)
    }

    /// Toggles the voice assistant on/off.
    func toggle() {
        if isActive {
            deactivate()
        } else {
            activate()
        }
    }

    /// Sends a text message to the assistant.
    func sendMessage(_ text: String) {
        guard !text.isEmpty else { return }
        realtimeService.sendTextMessage(text)
        userTranscript = text
    }

    /// Interrupts the current assistant response.
    func interrupt() {
        realtimeService.interruptResponse()
        HapticManager.shared.impact(style: .rigid)
    }

    /// Mutes/unmutes the microphone.
    func setMuted(_ muted: Bool) {
        realtimeService.setMuted(muted)
    }

    /// Retries connection after an error.
    func retry() {
        showError = false
        errorMessage = nil

        realtimeService.connect(
            voice: selectedVoice,
            instructions: customInstructions.isEmpty ? nil : customInstructions
        )
    }

    /// Dismisses the error message.
    func dismissError() {
        showError = false
        errorMessage = nil
    }

    // MARK: - Settings

    func saveSettings() {
        UserDefaults.standard.set(selectedVoice, forKey: "selectedVoice")
        UserDefaults.standard.set(customInstructions, forKey: "customInstructions")
    }

    // MARK: - Private Methods

    private func setupBindings() {
        // Bind to RealtimeService - only called on first activation
        realtimeService.$connectionState
            .receive(on: DispatchQueue.main)
            .assign(to: &$connectionState)

        realtimeService.$isListening
            .receive(on: DispatchQueue.main)
            .assign(to: &$isListening)

        realtimeService.$isSpeaking
            .receive(on: DispatchQueue.main)
            .assign(to: &$isSpeaking)

        realtimeService.$userTranscript
            .receive(on: DispatchQueue.main)
            .assign(to: &$userTranscript)

        realtimeService.$assistantTranscript
            .receive(on: DispatchQueue.main)
            .assign(to: &$assistantTranscript)

        realtimeService.$audioLevel
            .receive(on: DispatchQueue.main)
            .assign(to: &$audioLevel)

        realtimeService.$lastError
            .receive(on: DispatchQueue.main)
            .compactMap { $0?.localizedDescription }
            .sink { [weak self] error in
                self?.errorMessage = error
                self?.showError = true
            }
            .store(in: &cancellables)

        // Handle connection state changes
        $connectionState
            .sink { [weak self] state in
                switch state {
                case .failed:
                    self?.isActive = false
                    UIApplication.shared.isIdleTimerDisabled = false
                default:
                    break
                }
            }
            .store(in: &cancellables)
    }

    private func setupNotifications() {
        // Listen for activation notification
        NotificationCenter.default.publisher(for: .activateVoice)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.activate()
            }
            .store(in: &cancellables)

        // Listen for deactivation notification
        NotificationCenter.default.publisher(for: .deactivateVoice)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.deactivate()
            }
            .store(in: &cancellables)

        // Listen for app becoming active
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                // Check if we should auto-activate
                if AppState.shared.shouldActivateOnLaunch {
                    AppState.shared.shouldActivateOnLaunch = false
                    self?.activate()
                }
            }
            .store(in: &cancellables)

        // Listen for app entering background
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                // Optionally disconnect when entering background to save battery
                // self?.deactivate()
            }
            .store(in: &cancellables)
    }

    private func loadSettings() {
        if let voice = UserDefaults.standard.string(forKey: "selectedVoice") {
            selectedVoice = voice
        }
        if let instructions = UserDefaults.standard.string(forKey: "customInstructions") {
            customInstructions = instructions
        }
    }
}
