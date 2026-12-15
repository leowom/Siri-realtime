import Combine
import Foundation
import os
import UIKit

/// Drives the voice assistant screen: the connection, the transcripts and the settings.
@MainActor
class VoiceAssistantViewModel: ObservableObject {
    // MARK: - Published State

    @Published var isActive = false
    @Published var connectionState: RealtimeService.ConnectionState = .disconnected
    @Published var isListening = false
    @Published var isSpeaking = false
    @Published var userTranscript = ""
    @Published var assistantTranscript = ""
    @Published var errorMessage: String?
    @Published var showError = false

    // MARK: - Settings

    @Published var selectedVoice: String = "alloy"
    @Published var customInstructions: String = ""

    /// The built-in voices of OpenAI's Realtime models.
    let availableVoices = ["alloy", "ash", "ballad", "coral", "echo", "sage", "shimmer", "verse", "marin", "cedar"]

    // MARK: - Private State

    // Computed, so the services start only when the assistant is first used.
    private var realtimeService: RealtimeService { RealtimeService.shared }
    private var audioService: AudioService { AudioService.shared }
    private var cancellables = Set<AnyCancellable>()
    private var bindingsSetup = false

    init() {
        loadSettings()
        setupNotifications()
    }

    // MARK: - Actions

    /// Starts the assistant: activates the audio session and connects.
    func activate() {
        guard !isActive else { return }

        Logger.app.info("Activating the voice assistant")
        isActive = true

        if !bindingsSetup {
            setupBindings()
            bindingsSetup = true
        }

        // Keep the screen on during the conversation.
        UIApplication.shared.isIdleTimerDisabled = true

        audioService.activateAudioSession()
        realtimeService.connect(
            voice: selectedVoice,
            instructions: customInstructions.isEmpty ? nil : customInstructions
        )

        HapticManager.shared.impact(style: .medium)
    }

    /// Stops the assistant: disconnects and releases the audio session.
    func deactivate() {
        guard isActive else { return }

        Logger.app.info("Deactivating the voice assistant")
        isActive = false

        UIApplication.shared.isIdleTimerDisabled = false

        realtimeService.disconnect()
        audioService.deactivateAudioSession()

        userTranscript = ""
        assistantTranscript = ""

        HapticManager.shared.impact(style: .light)
    }

    func toggle() {
        if isActive {
            deactivate()
        } else {
            activate()
        }
    }

    /// Stops the assistant's reply.
    func interrupt() {
        realtimeService.interruptResponse()
        HapticManager.shared.impact(style: .rigid)
    }

    /// Connects again after an error.
    func retry() {
        showError = false
        errorMessage = nil

        realtimeService.connect(
            voice: selectedVoice,
            instructions: customInstructions.isEmpty ? nil : customInstructions
        )
    }

    func dismissError() {
        showError = false
        errorMessage = nil
    }

    // MARK: - Settings

    func saveSettings() {
        UserDefaults.standard.set(selectedVoice, forKey: "selectedVoice")
        UserDefaults.standard.set(customInstructions, forKey: "customInstructions")
    }

    private func loadSettings() {
        // Older builds offered voices the Realtime models don't have; those fall back to the default.
        if let voice = UserDefaults.standard.string(forKey: "selectedVoice"), availableVoices.contains(voice) {
            selectedVoice = voice
        }
        if let instructions = UserDefaults.standard.string(forKey: "customInstructions") {
            customInstructions = instructions
        }
    }

    // MARK: - Bindings

    /// Mirrors the realtime service's state. Set up on first activation.
    private func setupBindings() {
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

        realtimeService.$lastError
            .receive(on: DispatchQueue.main)
            .compactMap { $0?.localizedDescription }
            .sink { [weak self] error in
                self?.errorMessage = error
                self?.showError = true
            }
            .store(in: &cancellables)

        $connectionState
            .sink { [weak self] state in
                if case .failed = state {
                    self?.isActive = false
                    UIApplication.shared.isIdleTimerDisabled = false
                }
            }
            .store(in: &cancellables)
    }

    private func setupNotifications() {
        NotificationCenter.default.publisher(for: .activateVoice)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.activate()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .deactivateVoice)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.deactivate()
            }
            .store(in: &cancellables)

        // A launch from a shortcut or a link starts the assistant.
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                if AppState.shared.shouldActivateOnLaunch {
                    AppState.shared.shouldActivateOnLaunch = false
                    self?.activate()
                }
            }
            .store(in: &cancellables)
    }
}
