import Foundation
import WebRTC
import Combine

/// Service responsible for managing WebRTC connection to OpenAI's Realtime API.
/// Handles audio streaming, data channel events, and connection lifecycle.
class RealtimeService: NSObject, ObservableObject {

    // MARK: - Singleton

    static let shared = RealtimeService()

    // MARK: - Published Properties

    @Published var connectionState: ConnectionState = .disconnected
    @Published var isListening = false
    @Published var isSpeaking = false
    @Published var userTranscript = ""
    @Published var assistantTranscript = ""
    @Published var audioLevel: Float = 0.0
    @Published var lastError: RealtimeError?

    // MARK: - Connection State

    enum ConnectionState: Equatable {
        case disconnected
        case connecting
        case connected
        case reconnecting
        case failed(String)

        var isConnected: Bool {
            self == .connected
        }
    }

    // MARK: - Errors

    enum RealtimeError: LocalizedError {
        case tokenFailed(Error)
        case connectionFailed(String)
        case sdpCreationFailed
        case sdpExchangeFailed(String)
        case dataChannelFailed
        case disconnected

        var errorDescription: String? {
            switch self {
            case .tokenFailed(let error):
                return "Failed to get token: \(error.localizedDescription)"
            case .connectionFailed(let reason):
                return "Connection failed: \(reason)"
            case .sdpCreationFailed:
                return "Failed to create SDP offer"
            case .sdpExchangeFailed(let reason):
                return "SDP exchange failed: \(reason)"
            case .dataChannelFailed:
                return "Data channel creation failed"
            case .disconnected:
                return "Disconnected from server"
            }
        }
    }

    // MARK: - Private Properties

    private var peerConnection: RTCPeerConnection?
    private var dataChannel: RTCDataChannel?
    private var localAudioTrack: RTCAudioTrack?

    private let factory: RTCPeerConnectionFactory
    private let config: RTCConfiguration

    private var cancellables = Set<AnyCancellable>()
    private var reconnectAttempts = 0
    private let maxReconnectAttempts = 3

    // OpenAI Realtime API endpoint
    private let realtimeURL = "https://api.openai.com/v1/realtime"
    private let model = "gpt-4o-realtime-preview-2024-12-17"

    // MARK: - Initialization

    override init() {
        // Initialize WebRTC
        RTCInitializeSSL()

        // Create peer connection factory
        let encoderFactory = RTCDefaultVideoEncoderFactory()
        let decoderFactory = RTCDefaultVideoDecoderFactory()
        factory = RTCPeerConnectionFactory(
            encoderFactory: encoderFactory,
            decoderFactory: decoderFactory
        )

        // Configure ICE servers
        config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        config.continualGatheringPolicy = .gatherContinually
        config.bundlePolicy = .maxBundle
        config.rtcpMuxPolicy = .require
        config.tcpCandidatePolicy = .disabled
        config.iceServers = [
            RTCIceServer(urlStrings: ["stun:stun.l.google.com:19302"]),
            RTCIceServer(urlStrings: ["stun:stun1.l.google.com:19302"])
        ]

        super.init()

        print("[RealtimeService] Initialized")
    }

    deinit {
        disconnect()
        RTCCleanupSSL()
    }

    // MARK: - Public Methods

    /// Connects to OpenAI Realtime API using WebRTC.
    /// - Parameters:
    ///   - voice: Optional voice preference
    ///   - instructions: Optional custom instructions
    func connect(voice: String? = nil, instructions: String? = nil) async {
        guard connectionState != .connecting else {
            print("[RealtimeService] Already connecting...")
            return
        }

        await MainActor.run {
            connectionState = .connecting
            lastError = nil
            userTranscript = ""
            assistantTranscript = ""
        }

        do {
            // 1. Get ephemeral token from backend
            let token = try await TokenService.shared.getToken(voice: voice, instructions: instructions)
            print("[RealtimeService] Got ephemeral token")

            // 2. Create peer connection
            try await setupPeerConnection()

            // 3. Create and send SDP offer
            try await exchangeSDP(token: token)

            print("[RealtimeService] Connected successfully")

        } catch let error as RealtimeError {
            await handleError(error)
        } catch {
            await handleError(.connectionFailed(error.localizedDescription))
        }
    }

    /// Disconnects from the Realtime API.
    func disconnect() {
        print("[RealtimeService] Disconnecting...")

        localAudioTrack?.isEnabled = false
        localAudioTrack = nil

        dataChannel?.close()
        dataChannel = nil

        peerConnection?.close()
        peerConnection = nil

        DispatchQueue.main.async {
            self.connectionState = .disconnected
            self.isListening = false
            self.isSpeaking = false
        }
    }

    /// Sends an event to the Realtime API via data channel.
    func sendEvent(_ event: [String: Any]) {
        guard let dataChannel = dataChannel,
              dataChannel.readyState == .open else {
            print("[RealtimeService] Data channel not ready")
            return
        }

        do {
            let data = try JSONSerialization.data(withJSONObject: event)
            let buffer = RTCDataBuffer(data: data, isBinary: false)
            dataChannel.sendData(buffer)
            print("[RealtimeService] Sent event: \(event["type"] ?? "unknown")")
        } catch {
            print("[RealtimeService] Failed to send event: \(error)")
        }
    }

    /// Sends a text message to the assistant (for testing or push-to-talk mode).
    func sendTextMessage(_ text: String) {
        let event: [String: Any] = [
            "type": "conversation.item.create",
            "item": [
                "type": "message",
                "role": "user",
                "content": [
                    [
                        "type": "input_text",
                        "text": text
                    ]
                ]
            ]
        ]
        sendEvent(event)

        // Request response
        sendEvent(["type": "response.create"])
    }

    /// Interrupts the current assistant response.
    func interruptResponse() {
        sendEvent(["type": "response.cancel"])
    }

    /// Mutes/unmutes the local audio track.
    func setMuted(_ muted: Bool) {
        localAudioTrack?.isEnabled = !muted
        DispatchQueue.main.async {
            self.isListening = !muted
        }
    }

    // MARK: - Private Methods

    private func setupPeerConnection() async throws {
        // Create constraints
        let constraints = RTCMediaConstraints(
            mandatoryConstraints: nil,
            optionalConstraints: ["DtlsSrtpKeyAgreement": "true"]
        )

        // Create peer connection
        guard let pc = factory.peerConnection(
            with: config,
            constraints: constraints,
            delegate: self
        ) else {
            throw RealtimeError.connectionFailed("Failed to create peer connection")
        }
        peerConnection = pc

        // Create audio source and track
        let audioConstraints = RTCMediaConstraints(
            mandatoryConstraints: nil,
            optionalConstraints: nil
        )
        let audioSource = factory.audioSource(with: audioConstraints)
        let audioTrack = factory.audioTrack(with: audioSource, trackId: "audio0")
        audioTrack.isEnabled = true
        localAudioTrack = audioTrack

        // Add audio track to peer connection
        pc.add(audioTrack, streamIds: ["stream0"])

        // Create data channel for events
        let dataChannelConfig = RTCDataChannelConfiguration()
        dataChannelConfig.isOrdered = true
        dataChannelConfig.isNegotiated = false

        guard let dc = pc.dataChannel(forLabel: "oai-events", configuration: dataChannelConfig) else {
            throw RealtimeError.dataChannelFailed
        }
        dc.delegate = self
        dataChannel = dc

        print("[RealtimeService] Peer connection setup complete")
    }

    private func exchangeSDP(token: String) async throws {
        guard let pc = peerConnection else {
            throw RealtimeError.connectionFailed("No peer connection")
        }

        // Create SDP offer
        let constraints = RTCMediaConstraints(
            mandatoryConstraints: [
                "OfferToReceiveAudio": "true",
                "OfferToReceiveVideo": "false"
            ],
            optionalConstraints: nil
        )

        let offer: RTCSessionDescription
        do {
            offer = try await pc.offer(for: constraints)
        } catch {
            throw RealtimeError.sdpCreationFailed
        }

        // Set local description
        try await pc.setLocalDescription(offer)
        print("[RealtimeService] Local description set")

        // Send offer to OpenAI and get answer
        let answer = try await sendOfferToOpenAI(offer: offer, token: token)

        // Set remote description
        try await pc.setRemoteDescription(answer)
        print("[RealtimeService] Remote description set")
    }

    private func sendOfferToOpenAI(offer: RTCSessionDescription, token: String) async throws -> RTCSessionDescription {
        guard let url = URL(string: "\(realtimeURL)?model=\(model)") else {
            throw RealtimeError.connectionFailed("Invalid URL")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/sdp", forHTTPHeaderField: "Content-Type")
        request.httpBody = offer.sdp.data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw RealtimeError.sdpExchangeFailed("Invalid response")
        }

        guard httpResponse.statusCode == 201 else {
            let errorMessage = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw RealtimeError.sdpExchangeFailed("Status \(httpResponse.statusCode): \(errorMessage)")
        }

        guard let sdpString = String(data: data, encoding: .utf8) else {
            throw RealtimeError.sdpExchangeFailed("Invalid SDP response")
        }

        return RTCSessionDescription(type: .answer, sdp: sdpString)
    }

    private func handleError(_ error: RealtimeError) async {
        print("[RealtimeService] Error: \(error.localizedDescription)")

        await MainActor.run {
            self.lastError = error
            self.connectionState = .failed(error.localizedDescription)
        }

        // Attempt reconnection for certain errors
        if case .disconnected = error, reconnectAttempts < maxReconnectAttempts {
            reconnectAttempts += 1
            print("[RealtimeService] Attempting reconnection (\(reconnectAttempts)/\(maxReconnectAttempts))")

            await MainActor.run {
                self.connectionState = .reconnecting
            }

            try? await Task.sleep(nanoseconds: UInt64(pow(2.0, Double(reconnectAttempts))) * 1_000_000_000)
            await connect()
        } else {
            reconnectAttempts = 0
        }
    }

    private func handleServerEvent(_ event: [String: Any]) {
        guard let type = event["type"] as? String else { return }

        print("[RealtimeService] Received event: \(type)")

        switch type {
        case "session.created":
            handleSessionCreated(event)

        case "session.updated":
            print("[RealtimeService] Session updated")

        case "input_audio_buffer.speech_started":
            DispatchQueue.main.async {
                self.isListening = true
                self.isSpeaking = false
            }
            HapticManager.shared.impact(style: .light)

        case "input_audio_buffer.speech_stopped":
            DispatchQueue.main.async {
                self.isListening = false
            }

        case "conversation.item.input_audio_transcription.completed":
            if let transcript = event["transcript"] as? String {
                DispatchQueue.main.async {
                    self.userTranscript = transcript
                }
            }

        case "response.audio_transcript.delta":
            if let delta = event["delta"] as? String {
                DispatchQueue.main.async {
                    self.assistantTranscript += delta
                }
            }

        case "response.audio_transcript.done":
            if let transcript = event["transcript"] as? String {
                DispatchQueue.main.async {
                    self.assistantTranscript = transcript
                }
            }

        case "response.audio.delta":
            // Audio data is handled automatically by WebRTC
            DispatchQueue.main.async {
                self.isSpeaking = true
            }

        case "response.audio.done":
            DispatchQueue.main.async {
                self.isSpeaking = false
            }
            HapticManager.shared.notification(type: .success)

        case "response.done":
            DispatchQueue.main.async {
                self.isSpeaking = false
                self.assistantTranscript = ""
            }

        case "error":
            handleErrorEvent(event)

        default:
            break
        }
    }

    private func handleSessionCreated(_ event: [String: Any]) {
        print("[RealtimeService] Session created")

        DispatchQueue.main.async {
            self.connectionState = .connected
            self.isListening = true
        }

        reconnectAttempts = 0
        HapticManager.shared.notification(type: .success)

        // Optionally update session configuration
        // sendEvent(["type": "session.update", "session": [...]])
    }

    private func handleErrorEvent(_ event: [String: Any]) {
        let message = (event["error"] as? [String: Any])?["message"] as? String ?? "Unknown error"
        print("[RealtimeService] Server error: \(message)")

        DispatchQueue.main.async {
            self.lastError = .connectionFailed(message)
        }

        HapticManager.shared.notification(type: .error)
    }
}

// MARK: - RTCPeerConnectionDelegate

extension RealtimeService: RTCPeerConnectionDelegate {

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {
        print("[RealtimeService] Signaling state: \(stateChanged.rawValue)")
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {
        print("[RealtimeService] Remote stream added with \(stream.audioTracks.count) audio tracks")
        // Remote audio playback is automatic
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {
        print("[RealtimeService] Remote stream removed")
    }

    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {
        print("[RealtimeService] Negotiation needed")
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        print("[RealtimeService] ICE connection state: \(newState.rawValue)")

        switch newState {
        case .connected, .completed:
            DispatchQueue.main.async {
                if self.connectionState != .connected {
                    self.connectionState = .connected
                }
            }

        case .disconnected:
            DispatchQueue.main.async {
                self.connectionState = .reconnecting
            }

        case .failed:
            Task {
                await handleError(.disconnected)
            }

        default:
            break
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {
        print("[RealtimeService] ICE gathering state: \(newState.rawValue)")
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        print("[RealtimeService] ICE candidate generated")
        // ICE candidates are handled automatically via trickle ICE
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {
        print("[RealtimeService] ICE candidates removed")
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {
        print("[RealtimeService] Data channel opened: \(dataChannel.label)")
        if dataChannel.label == "oai-events" {
            dataChannel.delegate = self
            self.dataChannel = dataChannel
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange state: RTCPeerConnectionState) {
        print("[RealtimeService] Peer connection state: \(state.rawValue)")

        switch state {
        case .connected:
            DispatchQueue.main.async {
                self.connectionState = .connected
            }

        case .disconnected, .failed:
            Task {
                await handleError(.disconnected)
            }

        case .closed:
            DispatchQueue.main.async {
                self.connectionState = .disconnected
            }

        default:
            break
        }
    }
}

// MARK: - RTCDataChannelDelegate

extension RealtimeService: RTCDataChannelDelegate {

    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        print("[RealtimeService] Data channel state: \(dataChannel.readyState.rawValue)")

        if dataChannel.readyState == .open {
            print("[RealtimeService] Data channel ready")
        }
    }

    func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        guard !buffer.isBinary,
              let json = try? JSONSerialization.jsonObject(with: buffer.data) as? [String: Any] else {
            return
        }

        handleServerEvent(json)
    }
}
