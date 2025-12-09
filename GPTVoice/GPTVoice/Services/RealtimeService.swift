import Foundation
import WebRTC
import Combine

/// Service responsible for managing WebRTC connection to OpenAI's Realtime API.
/// All WebRTC operations run on a dedicated background queue to avoid UI blocking.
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
    @Published var pendingFunctionCall: FunctionCall?
    @Published var isExecutingFunction = false

    // MARK: - Function Call Model

    struct FunctionCall: Identifiable {
        let id: String  // call_id from OpenAI
        let name: String
        let arguments: [String: Any]

        var argumentsJSON: String {
            guard let data = try? JSONSerialization.data(withJSONObject: arguments),
                  let string = String(data: data, encoding: .utf8) else {
                return "{}"
            }
            return string
        }
    }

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

    private var factory: RTCPeerConnectionFactory?
    private var config: RTCConfiguration?

    // Dedicated queue for ALL WebRTC operations - never touch WebRTC from main thread
    private let webrtcQueue = DispatchQueue(label: "com.gptvoice.webrtc", qos: .userInitiated)

    private var cancellables = Set<AnyCancellable>()
    private var reconnectAttempts = 0
    private let maxReconnectAttempts = 3
    private var isInitialized = false

    // Backend URL for unified interface
    private var backendURL: String {
        if let configuredURL = Bundle.main.object(forInfoDictionaryKey: "BackendURL") as? String {
            return configuredURL
        }
        return "http://localhost:8000"
    }

    // MARK: - Initialization

    override init() {
        super.init()
        print("[RealtimeService] Created (lazy initialization)")
    }

    deinit {
        disconnect()
    }

    // Lazy initialization of WebRTC - called on background queue
    private func initializeWebRTCIfNeeded() {
        guard !isInitialized else { return }
        isInitialized = true

        print("[RealtimeService] Initializing WebRTC on background queue...")

        RTCInitializeSSL()

        let encoderFactory = RTCDefaultVideoEncoderFactory()
        let decoderFactory = RTCDefaultVideoDecoderFactory()
        factory = RTCPeerConnectionFactory(
            encoderFactory: encoderFactory,
            decoderFactory: decoderFactory
        )

        let rtcConfig = RTCConfiguration()
        rtcConfig.sdpSemantics = .unifiedPlan
        rtcConfig.continualGatheringPolicy = .gatherContinually
        rtcConfig.bundlePolicy = .maxBundle
        rtcConfig.rtcpMuxPolicy = .require
        rtcConfig.tcpCandidatePolicy = .disabled
        rtcConfig.iceServers = [
            RTCIceServer(urlStrings: ["stun:stun.l.google.com:19302"])
        ]
        config = rtcConfig

        print("[RealtimeService] WebRTC initialized")
    }

    // MARK: - Public Methods

    /// Connects to OpenAI Realtime API using WebRTC.
    /// This method returns immediately - connection happens in background.
    func connect(voice: String? = nil, instructions: String? = nil) {
        // Update UI state immediately on main thread
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            guard self.connectionState != .connecting else {
                print("[RealtimeService] Already connecting...")
                return
            }
            self.connectionState = .connecting
            self.lastError = nil
            self.userTranscript = ""
            self.assistantTranscript = ""
        }

        print("[RealtimeService] Starting connection...")

        // All WebRTC work happens on background queue
        webrtcQueue.async { [weak self] in
            self?.performConnection(voice: voice, instructions: instructions)
        }
    }

    private func performConnection(voice: String?, instructions: String?) {
        // Initialize WebRTC if needed (on background queue)
        initializeWebRTCIfNeeded()

        guard let factory = factory, let config = config else {
            updateStateOnMain(.failed("WebRTC not initialized"))
            return
        }

        do {
            // 1. Create peer connection
            print("[RealtimeService] Step 1: Creating peer connection...")
            let constraints = RTCMediaConstraints(
                mandatoryConstraints: nil,
                optionalConstraints: nil
            )

            guard let pc = factory.peerConnection(
                with: config,
                constraints: constraints,
                delegate: self
            ) else {
                throw RealtimeError.connectionFailed("Failed to create peer connection")
            }
            peerConnection = pc

            // 2. Create audio track
            print("[RealtimeService] Step 2: Creating audio track...")
            let audioConstraints = RTCMediaConstraints(
                mandatoryConstraints: nil,
                optionalConstraints: nil
            )
            let audioSource = factory.audioSource(with: audioConstraints)
            let audioTrack = factory.audioTrack(with: audioSource, trackId: "audio0")
            audioTrack.isEnabled = true
            localAudioTrack = audioTrack
            pc.add(audioTrack, streamIds: ["stream0"])

            // 3. Create data channel
            print("[RealtimeService] Step 3: Creating data channel...")
            let dataChannelConfig = RTCDataChannelConfiguration()
            dataChannelConfig.isOrdered = true

            guard let dc = pc.dataChannel(forLabel: "oai-events", configuration: dataChannelConfig) else {
                throw RealtimeError.dataChannelFailed
            }
            dc.delegate = self
            dataChannel = dc

            print("[RealtimeService] Step 4: Creating SDP offer...")

            // 4. Create offer (callback-based, non-blocking)
            let offerConstraints = RTCMediaConstraints(
                mandatoryConstraints: [
                    "OfferToReceiveAudio": "true",
                    "OfferToReceiveVideo": "false"
                ],
                optionalConstraints: nil
            )

            pc.offer(for: offerConstraints) { [weak self] sdp, error in
                guard let self = self else { return }

                if let error = error {
                    print("[RealtimeService] Failed to create offer: \(error)")
                    self.updateStateOnMain(.failed("Failed to create offer"))
                    return
                }

                guard let offer = sdp else {
                    self.updateStateOnMain(.failed("No SDP offer"))
                    return
                }

                print("[RealtimeService] Step 5: Setting local description...")

                pc.setLocalDescription(offer) { [weak self] error in
                    guard let self = self else { return }

                    if let error = error {
                        print("[RealtimeService] Failed to set local description: \(error)")
                        self.updateStateOnMain(.failed("Failed to set local description"))
                        return
                    }

                    print("[RealtimeService] Step 6: Sending to backend...")
                    self.sendOfferToBackend(offer: offer, voice: voice, instructions: instructions)
                }
            }

        } catch {
            print("[RealtimeService] Connection error: \(error)")
            updateStateOnMain(.failed(error.localizedDescription))
        }
    }

    private func sendOfferToBackend(offer: RTCSessionDescription, voice: String?, instructions: String?) {
        guard var urlComponents = URLComponents(string: "\(backendURL)/api/realtime/session") else {
            updateStateOnMain(.failed("Invalid backend URL"))
            return
        }

        var queryItems: [URLQueryItem] = []
        if let voice = voice {
            queryItems.append(URLQueryItem(name: "voice", value: voice))
        }
        if let instructions = instructions {
            queryItems.append(URLQueryItem(name: "instructions", value: instructions))
        }
        if !queryItems.isEmpty {
            urlComponents.queryItems = queryItems
        }

        guard let url = urlComponents.url else {
            updateStateOnMain(.failed("Invalid URL"))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/sdp", forHTTPHeaderField: "Content-Type")
        request.httpBody = offer.sdp.data(using: .utf8)
        request.timeoutInterval = 30

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self else { return }

            if let error = error {
                print("[RealtimeService] Network error: \(error)")
                self.updateStateOnMain(.failed("Network error"))
                return
            }

            guard let httpResponse = response as? HTTPURLResponse else {
                self.updateStateOnMain(.failed("Invalid response"))
                return
            }

            print("[RealtimeService] Backend response: \(httpResponse.statusCode)")

            guard httpResponse.statusCode == 200 || httpResponse.statusCode == 201 else {
                let errorMsg = data.flatMap { String(data: $0, encoding: .utf8) } ?? "Unknown"
                print("[RealtimeService] Backend error: \(errorMsg)")
                self.updateStateOnMain(.failed("Server error: \(httpResponse.statusCode)"))
                return
            }

            guard let data = data, let sdpString = String(data: data, encoding: .utf8) else {
                self.updateStateOnMain(.failed("Invalid SDP response"))
                return
            }

            print("[RealtimeService] Step 7: Got SDP answer, setting remote description...")

            let answer = RTCSessionDescription(type: .answer, sdp: sdpString)

            self.webrtcQueue.async {
                self.peerConnection?.setRemoteDescription(answer) { [weak self] error in
                    if let error = error {
                        print("[RealtimeService] Failed to set remote description: \(error)")
                        self?.updateStateOnMain(.failed("Failed to set remote description"))
                        return
                    }
                    print("[RealtimeService] Step 8: Connection established!")
                }
            }
        }.resume()
    }

    private func updateStateOnMain(_ state: ConnectionState) {
        DispatchQueue.main.async { [weak self] in
            self?.connectionState = state
            if case .failed(let msg) = state {
                self?.lastError = .connectionFailed(msg)
            }
        }
    }

    /// Disconnects from the Realtime API.
    func disconnect() {
        webrtcQueue.async { [weak self] in
            guard let self = self else { return }

            print("[RealtimeService] Disconnecting...")

            self.localAudioTrack?.isEnabled = false
            self.localAudioTrack = nil

            self.dataChannel?.close()
            self.dataChannel = nil

            self.peerConnection?.close()
            self.peerConnection = nil

            DispatchQueue.main.async {
                self.connectionState = .disconnected
                self.isListening = false
                self.isSpeaking = false
            }
        }
    }

    /// Sends an event to the Realtime API via data channel.
    func sendEvent(_ event: [String: Any]) {
        webrtcQueue.async { [weak self] in
            guard let self = self,
                  let dataChannel = self.dataChannel,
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
    }

    /// Sends a text message to the assistant.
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
        sendEvent(["type": "response.create"])
    }

    /// Interrupts the current assistant response.
    func interruptResponse() {
        sendEvent(["type": "response.cancel"])
    }

    /// Mutes/unmutes the local audio track.
    func setMuted(_ muted: Bool) {
        webrtcQueue.async { [weak self] in
            self?.localAudioTrack?.isEnabled = !muted
            DispatchQueue.main.async {
                self?.isListening = !muted
            }
        }
    }

    // MARK: - Function Calling

    /// Executes the pending function call by calling the backend
    private func executeFunctionCall() {
        guard let functionCall = pendingFunctionCall else { return }

        DispatchQueue.main.async { [weak self] in
            self?.isExecutingFunction = true
        }

        print("[RealtimeService] Executing function: \(functionCall.name)")

        // Build request to backend
        guard let url = URL(string: "\(backendURL)/api/ghl/execute") else {
            sendFunctionError(callId: functionCall.id, error: "Invalid backend URL")
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30

        let payload: [String: Any] = [
            "function_name": functionCall.name,
            "arguments": functionCall.arguments,
            "call_id": functionCall.id
        ]

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        } catch {
            sendFunctionError(callId: functionCall.id, error: "Failed to encode request")
            return
        }

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self else { return }

            DispatchQueue.main.async {
                self.isExecutingFunction = false
                self.pendingFunctionCall = nil
            }

            if let error = error {
                print("[RealtimeService] Function call network error: \(error)")
                self.sendFunctionError(callId: functionCall.id, error: error.localizedDescription)
                return
            }

            guard let data = data else {
                self.sendFunctionError(callId: functionCall.id, error: "No response data")
                return
            }

            do {
                if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    if let success = json["success"] as? Bool, success,
                       let result = json["result"] {
                        // Convert result to JSON string for OpenAI
                        let resultData = try JSONSerialization.data(withJSONObject: result)
                        let resultString = String(data: resultData, encoding: .utf8) ?? "{}"
                        self.sendFunctionResult(callId: functionCall.id, result: resultString)
                    } else if let errorMsg = json["error"] as? String {
                        self.sendFunctionError(callId: functionCall.id, error: errorMsg)
                    } else {
                        self.sendFunctionError(callId: functionCall.id, error: "Unknown error")
                    }
                }
            } catch {
                print("[RealtimeService] Failed to parse function response: \(error)")
                self.sendFunctionError(callId: functionCall.id, error: "Invalid response format")
            }
        }.resume()
    }

    /// Sends the function result back to OpenAI
    private func sendFunctionResult(callId: String, result: String) {
        print("[RealtimeService] Sending function result for call: \(callId)")

        // Create conversation item with function output
        let outputEvent: [String: Any] = [
            "type": "conversation.item.create",
            "item": [
                "type": "function_call_output",
                "call_id": callId,
                "output": result
            ]
        ]
        sendEvent(outputEvent)

        // Request a new response from the model
        sendEvent(["type": "response.create"])

        HapticManager.shared.impact(style: .medium)
    }

    /// Sends a function error back to OpenAI
    private func sendFunctionError(callId: String, error: String) {
        print("[RealtimeService] Sending function error for call: \(callId) - \(error)")

        let errorResult = ["error": error]
        guard let errorData = try? JSONSerialization.data(withJSONObject: errorResult),
              let errorString = String(data: errorData, encoding: .utf8) else {
            return
        }

        sendFunctionResult(callId: callId, result: errorString)
    }

    // MARK: - Event Handling

    private func handleServerEvent(_ event: [String: Any]) {
        guard let type = event["type"] as? String else { return }

        print("[RealtimeService] Received event: \(type)")

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }

            switch type {
            case "session.created":
                self.connectionState = .connected
                self.isListening = true
                self.reconnectAttempts = 0
                HapticManager.shared.notification(type: .success)

            case "session.updated":
                print("[RealtimeService] Session updated")

            case "input_audio_buffer.speech_started":
                self.isListening = true
                self.isSpeaking = false
                HapticManager.shared.impact(style: .light)

            case "input_audio_buffer.speech_stopped":
                self.isListening = false

            case "conversation.item.input_audio_transcription.completed":
                if let transcript = event["transcript"] as? String {
                    self.userTranscript = transcript
                }

            case "response.audio_transcript.delta":
                if let delta = event["delta"] as? String {
                    self.assistantTranscript += delta
                }

            case "response.audio_transcript.done":
                if let transcript = event["transcript"] as? String {
                    self.assistantTranscript = transcript
                }

            case "response.audio.delta":
                self.isSpeaking = true

            case "response.audio.done":
                self.isSpeaking = false
                HapticManager.shared.notification(type: .success)

            case "response.done":
                self.isSpeaking = false
                self.assistantTranscript = ""

                // Check for function calls in the response
                if let response = event["response"] as? [String: Any],
                   let output = response["output"] as? [[String: Any]] {
                    for item in output {
                        if let itemType = item["type"] as? String,
                           itemType == "function_call",
                           let callId = item["call_id"] as? String,
                           let name = item["name"] as? String,
                           let argsString = item["arguments"] as? String,
                           let argsData = argsString.data(using: .utf8),
                           let args = try? JSONSerialization.jsonObject(with: argsData) as? [String: Any] {
                            print("[RealtimeService] Function call received: \(name)")
                            self.pendingFunctionCall = FunctionCall(id: callId, name: name, arguments: args)
                            self.executeFunctionCall()
                        }
                    }
                }

            case "error":
                let message = (event["error"] as? [String: Any])?["message"] as? String ?? "Unknown error"
                print("[RealtimeService] Server error: \(message)")
                self.lastError = .connectionFailed(message)
                HapticManager.shared.notification(type: .error)

            default:
                break
            }
        }
    }
}

// MARK: - RTCPeerConnectionDelegate

extension RealtimeService: RTCPeerConnectionDelegate {

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {
        print("[RealtimeService] Signaling state: \(stateChanged.rawValue)")
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {
        print("[RealtimeService] Remote stream added with \(stream.audioTracks.count) audio tracks")
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {
        print("[RealtimeService] Remote stream removed")
    }

    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {
        print("[RealtimeService] Negotiation needed")
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        let stateNames = ["new", "checking", "connected", "completed", "failed", "disconnected", "closed", "count"]
        let stateName = newState.rawValue < stateNames.count ? stateNames[Int(newState.rawValue)] : "unknown"
        print("[RealtimeService] ICE state: \(stateName)")

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }

            switch newState {
            case .connected, .completed:
                print("[RealtimeService] ICE connected!")
                if self.connectionState != .connected {
                    self.connectionState = .connected
                }

            case .disconnected:
                print("[RealtimeService] ICE disconnected")
                self.connectionState = .reconnecting

            case .failed:
                print("[RealtimeService] ICE failed")
                self.connectionState = .failed("Connection failed")

            default:
                break
            }
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {
        print("[RealtimeService] ICE gathering state: \(newState.rawValue)")
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        print("[RealtimeService] ICE candidate generated")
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

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }

            switch state {
            case .connected:
                self.connectionState = .connected

            case .disconnected, .failed:
                self.connectionState = .failed("Disconnected")

            case .closed:
                self.connectionState = .disconnected

            default:
                break
            }
        }
    }
}

// MARK: - RTCDataChannelDelegate

extension RealtimeService: RTCDataChannelDelegate {

    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        let stateNames = ["connecting", "open", "closing", "closed"]
        let stateName = dataChannel.readyState.rawValue < stateNames.count ? stateNames[Int(dataChannel.readyState.rawValue)] : "unknown"
        print("[RealtimeService] Data channel state: \(stateName)")

        if dataChannel.readyState == .open {
            print("[RealtimeService] Data channel ready!")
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
