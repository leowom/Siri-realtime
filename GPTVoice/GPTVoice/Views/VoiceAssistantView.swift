import SwiftUI

/// Main view for the Voice Assistant interface.
/// Displays connection status, audio visualization, and transcripts.
struct VoiceAssistantView: View {
    @StateObject private var viewModel = VoiceAssistantViewModel()
    @EnvironmentObject var appState: AppState

    @State private var showSettings = false

    var body: some View {
        ZStack {
            // Background gradient
            backgroundGradient

            VStack(spacing: 0) {
                // Header
                headerView

                Spacer()

                // Main content area
                mainContentView

                Spacer()

                // Bottom controls
                bottomControlsView
            }
            .padding()
        }
        .onAppear {
            // Auto-activate if launched from shortcut
            if appState.shouldActivateOnLaunch {
                appState.shouldActivateOnLaunch = false
                viewModel.activate()
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(viewModel: viewModel)
        }
        .alert("Error", isPresented: $viewModel.showError) {
            Button("Retry") {
                viewModel.retry()
            }
            Button("Dismiss", role: .cancel) {
                viewModel.dismissError()
            }
        } message: {
            Text(viewModel.errorMessage ?? "An unknown error occurred")
        }
    }

    // MARK: - Background

    private var backgroundGradient: some View {
        LinearGradient(
            colors: backgroundColors,
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.5), value: viewModel.isActive)
    }

    private var backgroundColors: [Color] {
        if viewModel.isSpeaking {
            return [Color(hex: "1a237e"), Color(hex: "311b92")]
        } else if viewModel.isListening {
            return [Color(hex: "004d40"), Color(hex: "1b5e20")]
        } else if viewModel.isActive {
            return [Color(hex: "263238"), Color(hex: "37474f")]
        } else {
            return [Color(hex: "121212"), Color(hex: "1e1e1e")]
        }
    }

    // MARK: - Header

    private var headerView: some View {
        HStack {
            // Connection status indicator
            connectionStatusView

            Spacer()

            // Settings button
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gear")
                    .font(.title2)
                    .foregroundColor(.white.opacity(0.7))
            }
        }
        .padding(.horizontal)
    }

    private var connectionStatusView: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusColor)
                .frame(width: 10, height: 10)

            Text(statusText)
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.7))
        }
    }

    private var statusColor: Color {
        switch viewModel.connectionState {
        case .connected:
            return .green
        case .connecting, .reconnecting:
            return .yellow
        case .disconnected:
            return .gray
        case .failed:
            return .red
        }
    }

    private var statusText: String {
        switch viewModel.connectionState {
        case .connected:
            return "Connected"
        case .connecting:
            return "Connecting..."
        case .reconnecting:
            return "Reconnecting..."
        case .disconnected:
            return "Disconnected"
        case .failed(let reason):
            return "Failed: \(reason)"
        }
    }

    // MARK: - Main Content

    private var mainContentView: some View {
        VStack(spacing: 30) {
            // Waveform visualization
            WaveformView(
                isActive: viewModel.isActive,
                isListening: viewModel.isListening,
                isSpeaking: viewModel.isSpeaking,
                audioLevel: viewModel.audioLevel
            )
            .frame(height: 200)

            // Transcripts
            transcriptView
        }
    }

    private var transcriptView: some View {
        VStack(spacing: 16) {
            // User transcript
            if !viewModel.userTranscript.isEmpty {
                TranscriptBubble(
                    text: viewModel.userTranscript,
                    isUser: true
                )
            }

            // Assistant transcript (real-time)
            if !viewModel.assistantTranscript.isEmpty {
                TranscriptBubble(
                    text: viewModel.assistantTranscript,
                    isUser: false
                )
            }
        }
        .padding(.horizontal)
        .frame(maxHeight: 200)
    }

    // MARK: - Bottom Controls

    private var bottomControlsView: some View {
        VStack(spacing: 20) {
            // State indicator text
            stateIndicatorText

            // Main action button
            mainActionButton

            // Interrupt button (when speaking)
            if viewModel.isSpeaking {
                interruptButton
            }
        }
    }

    private var stateIndicatorText: some View {
        Text(stateText)
            .font(.headline)
            .foregroundColor(.white.opacity(0.8))
            .animation(.easeInOut, value: viewModel.isListening)
    }

    private var stateText: String {
        if viewModel.isSpeaking {
            return "Assistant is speaking..."
        } else if viewModel.isListening {
            return "Listening..."
        } else if viewModel.connectionState == .connecting {
            return "Connecting..."
        } else if viewModel.isActive {
            return "Ready"
        } else {
            return "Tap to start"
        }
    }

    private var mainActionButton: some View {
        Button {
            viewModel.toggle()
        } label: {
            ZStack {
                // Outer ring (animated when active)
                Circle()
                    .stroke(
                        viewModel.isActive ? Color.white.opacity(0.3) : Color.clear,
                        lineWidth: 2
                    )
                    .frame(width: 100, height: 100)
                    .scaleEffect(viewModel.isListening ? 1.2 : 1.0)
                    .animation(
                        viewModel.isListening ?
                            .easeInOut(duration: 1.0).repeatForever(autoreverses: true) :
                            .default,
                        value: viewModel.isListening
                    )

                // Main button
                Circle()
                    .fill(buttonGradient)
                    .frame(width: 80, height: 80)
                    .shadow(color: .black.opacity(0.3), radius: 10, x: 0, y: 5)

                // Icon
                Image(systemName: viewModel.isActive ? "stop.fill" : "mic.fill")
                    .font(.system(size: 30))
                    .foregroundColor(.white)
            }
        }
        .buttonStyle(.plain)
    }

    private var buttonGradient: LinearGradient {
        if viewModel.isActive {
            return LinearGradient(
                colors: [Color.red, Color.red.opacity(0.8)],
                startPoint: .top,
                endPoint: .bottom
            )
        } else {
            return LinearGradient(
                colors: [Color.blue, Color.purple],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var interruptButton: some View {
        Button {
            viewModel.interrupt()
        } label: {
            HStack {
                Image(systemName: "hand.raised.fill")
                Text("Interrupt")
            }
            .font(.subheadline.weight(.medium))
            .foregroundColor(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(Color.orange.opacity(0.8))
            .cornerRadius(20)
        }
        .transition(.scale.combined(with: .opacity))
    }
}

// MARK: - Transcript Bubble

struct TranscriptBubble: View {
    let text: String
    let isUser: Bool

    var body: some View {
        HStack {
            if isUser { Spacer() }

            Text(text)
                .font(.body)
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(bubbleColor)
                .cornerRadius(20)
                .frame(maxWidth: 280, alignment: isUser ? .trailing : .leading)

            if !isUser { Spacer() }
        }
    }

    private var bubbleColor: Color {
        isUser ? Color.blue.opacity(0.6) : Color.gray.opacity(0.4)
    }
}

// MARK: - Settings View

struct SettingsView: View {
    @ObservedObject var viewModel: VoiceAssistantViewModel
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationView {
            Form {
                Section("Voice") {
                    Picker("Select Voice", selection: $viewModel.selectedVoice) {
                        ForEach(viewModel.availableVoices, id: \.self) { voice in
                            Text(voice.capitalized).tag(voice)
                        }
                    }
                }

                Section("Custom Instructions") {
                    TextEditor(text: $viewModel.customInstructions)
                        .frame(height: 100)
                }

                Section("About") {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text("1.0.0")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        viewModel.saveSettings()
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - Color Extension

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: // RGB (12-bit)
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // ARGB (32-bit)
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}

#Preview {
    VoiceAssistantView()
        .environmentObject(AppState.shared)
}
