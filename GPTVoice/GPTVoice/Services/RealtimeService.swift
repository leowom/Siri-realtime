import Combine
import Foundation
import GPTVoiceCore
import os
import WebRTC

/// Talks to the OpenAI Realtime API over WebRTC and publishes the conversation's state.
///
/// The app sends its SDP offer to the backend, which adds the API key, forwards the offer to
/// OpenAI and returns the answer. Audio then flows over the peer connection, and events over
/// the `oai-events` data channel. Every WebRTC call runs on a dedicated serial queue, so none
/// of them blocks the main thread. The published properties change on the main thread.
class RealtimeService: NSObject, ObservableObject {
    static let shared = RealtimeService()

    // MARK: - Published State

    @Published var connectionState: ConnectionState = .disconnected
    @Published var isListening = false
    @Published var isSpeaking = false
    @Published var userTranscript = ""
    @Published var assistantTranscript = ""
    @Published var lastError: RealtimeError?

    enum ConnectionState: Equatable {
        case disconnected
        case connecting
        case connected
        case reconnecting
        case failed(String)
    }

    enum RealtimeError: LocalizedError {
        case connectionFailed(String)
        case dataChannelFailed

        var errorDescription: String? {
            switch self {
            case let .connectionFailed(reason):
                "Connection failed: \(reason)"
            case .dataChannelFailed:
                "Data channel creation failed"
            }
        }
    }

    // MARK: - Private State

    private let backend = BackendAPI(
        baseURL: Bundle.main.object(forInfoDictionaryKey: "BackendURL") as? String
    )

    /// The queue for every WebRTC call. None of them runs on the main thread.
    private let webrtcQueue = DispatchQueue(label: "com.gptvoice.webrtc", qos: .userInitiated)

    private var factory: RTCPeerConnectionFactory?
    private var config: RTCConfiguration?
    private var isInitialized = false

    private var peerConnection: RTCPeerConnection?
    private var dataChannel: RTCDataChannel?
    private var localAudioTrack: RTCAudioTrack?

    /// Sets up WebRTC the first time the app connects. Runs on `webrtcQueue`.
    private func initializeWebRTCIfNeeded() {
        guard !isInitialized else { return }
        isInitialized = true

        RTCInitializeSSL()
        factory = RTCPeerConnectionFactory(
            encoderFactory: RTCDefaultVideoEncoderFactory(),
            decoderFactory: RTCDefaultVideoDecoderFactory()
        )

        let rtcConfig = RTCConfiguration()
        rtcConfig.sdpSemantics = .unifiedPlan
        rtcConfig.continualGatheringPolicy = .gatherContinually
        rtcConfig.bundlePolicy = .maxBundle
        rtcConfig.rtcpMuxPolicy = .require
        rtcConfig.tcpCandidatePolicy = .disabled
        rtcConfig.iceServers = [RTCIceServer(urlStrings: ["stun:stun.l.google.com:19302"])]
        config = rtcConfig

        Logger.realtime.debug("WebRTC initialized")
    }

    // MARK: - Connection

    /// Starts connecting and returns at once. The connection is set up in the background.
    func connect(voice: String? = nil, instructions: String? = nil) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard connectionState != .connecting else {
                Logger.realtime.debug("Already connecting")
                return
            }
            connectionState = .connecting
            lastError = nil
            userTranscript = ""
            assistantTranscript = ""
        }

        Logger.realtime.info("Connecting")
        webrtcQueue.async { [weak self] in
            self?.performConnection(voice: voice, instructions: instructions)
        }
    }

    /// Sets up the peer connection and sends the offer. Runs on `webrtcQueue`.
    private func performConnection(voice: String?, instructions: String?) {
        initializeWebRTCIfNeeded()

        guard let factory, let config else {
            fail("WebRTC not initialized")
            return
        }

        do {
            let connection = try makePeerConnection(factory: factory, config: config)
            createOffer(on: connection, voice: voice, instructions: instructions)
        } catch {
            fail(error.localizedDescription)
        }
    }

    /// Creates the peer connection with the microphone's audio track and the `oai-events` data
    /// channel. Runs on `webrtcQueue`.
    private func makePeerConnection(
        factory: RTCPeerConnectionFactory,
        config: RTCConfiguration
    ) throws -> RTCPeerConnection {
        let noConstraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        let connection = factory.peerConnection(with: config, constraints: noConstraints, delegate: self)
        guard let connection else {
            throw RealtimeError.connectionFailed("Failed to create peer connection")
        }
        peerConnection = connection

        let audioTrack = factory.audioTrack(with: factory.audioSource(with: noConstraints), trackId: "audio0")
        audioTrack.isEnabled = true
        localAudioTrack = audioTrack
        connection.add(audioTrack, streamIds: ["stream0"])

        let channelConfig = RTCDataChannelConfiguration()
        channelConfig.isOrdered = true
        guard let channel = connection.dataChannel(forLabel: "oai-events", configuration: channelConfig) else {
            throw RealtimeError.dataChannelFailed
        }
        channel.delegate = self
        dataChannel = channel

        return connection
    }

    /// Creates the SDP offer, sets it as the local description and sends it to the backend.
    private func createOffer(on connection: RTCPeerConnection, voice: String?, instructions: String?) {
        let constraints = RTCMediaConstraints(
            mandatoryConstraints: ["OfferToReceiveAudio": "true", "OfferToReceiveVideo": "false"],
            optionalConstraints: nil
        )
        connection.offer(for: constraints) { [weak self] sdp, error in
            guard let self else { return }
            if let error {
                fail("Failed to create offer", error: error)
                return
            }
            guard let offer = sdp else {
                fail("No SDP offer")
                return
            }

            connection.setLocalDescription(offer) { [weak self] error in
                guard let self else { return }
                if let error {
                    fail("Failed to set local description", error: error)
                    return
                }
                sendOfferToBackend(offer: offer, voice: voice, instructions: instructions)
            }
        }
    }

    /// Posts the SDP offer to the backend and applies the SDP answer it returns.
    private func sendOfferToBackend(offer: RTCSessionDescription, voice: String?, instructions: String?) {
        guard let url = backend.realtimeSessionURL(voice: voice, instructions: instructions) else {
            fail("Invalid backend URL")
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/sdp", forHTTPHeaderField: "Content-Type")
        request.httpBody = offer.sdp.data(using: .utf8)
        request.timeoutInterval = 30

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }

            if let error {
                fail("Network error", error: error)
                return
            }
            guard let httpResponse = response as? HTTPURLResponse else {
                fail("Invalid response")
                return
            }
            guard httpResponse.statusCode == 200 || httpResponse.statusCode == 201 else {
                let body = data.flatMap { String(data: $0, encoding: .utf8) } ?? "Unknown"
                Logger.realtime.error("Backend replied \(httpResponse.statusCode): \(body, privacy: .public)")
                fail("Server error: \(httpResponse.statusCode)")
                return
            }
            guard let data, let sdp = String(data: data, encoding: .utf8) else {
                fail("Invalid SDP response")
                return
            }

            let answer = RTCSessionDescription(type: .answer, sdp: sdp)
            webrtcQueue.async { [weak self] in
                self?.peerConnection?.setRemoteDescription(answer) { error in
                    if let error {
                        self?.fail("Failed to set remote description", error: error)
                        return
                    }
                    Logger.realtime.info("Connection established")
                }
            }
        }.resume()
    }

    /// Logs a connection failure and shows it in the UI.
    private func fail(_ reason: String, error: Error? = nil) {
        if let error {
            Logger.realtime.error(reason, error)
        } else {
            Logger.realtime.error("\(reason, privacy: .public)")
        }
        updateStateOnMain(.failed(reason))
    }

    private func updateStateOnMain(_ state: ConnectionState) {
        DispatchQueue.main.async { [weak self] in
            self?.connectionState = state
            if case let .failed(message) = state {
                self?.lastError = .connectionFailed(message)
            }
        }
    }

    /// Closes the connection.
    func disconnect() {
        webrtcQueue.async { [weak self] in
            guard let self else { return }
            Logger.realtime.info("Disconnecting")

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
    }

    // MARK: - Client Events

    /// Stops the assistant's reply.
    func interruptResponse() {
        sendEvent(ClientEvent.cancelResponse)
        sendEvent(ClientEvent.clearOutputAudio)
    }

    /// Sends an event to the Realtime API over the data channel.
    private func sendEvent(_ event: [String: Any]) {
        webrtcQueue.async { [weak self] in
            guard let dataChannel = self?.dataChannel, dataChannel.readyState == .open else {
                Logger.realtime.error("Data channel not ready")
                return
            }
            do {
                let data = try JSONSerialization.data(withJSONObject: event)
                dataChannel.sendData(RTCDataBuffer(data: data, isBinary: false))
                Logger.realtime.debug("Sent \(event["type"] as? String ?? "unknown", privacy: .public)")
            } catch {
                Logger.realtime.error("Failed to send an event", error)
            }
        }
    }
}

// MARK: - Server Events and Function Calls

extension RealtimeService {
    /// Updates the published state for an event. Runs on the main thread.
    private func handle(_ event: ServerEvent) {
        switch event {
        case .sessionCreated:
            connectionState = .connected
            isListening = true
            HapticManager.shared.notification(type: .success)

        case .speechStarted:
            isListening = true
            isSpeaking = false
            HapticManager.shared.impact(style: .light)

        case .speechStopped:
            isListening = false

        case let .userTranscript(transcript):
            userTranscript = transcript

        case let .assistantTranscriptDelta(delta):
            assistantTranscript += delta

        case let .assistantTranscriptDone(transcript):
            assistantTranscript = transcript

        case .assistantAudioStarted:
            isSpeaking = true

        case .assistantAudioStopped:
            isSpeaking = false
            HapticManager.shared.notification(type: .success)

        case let .responseDone(functionCalls):
            isSpeaking = false
            assistantTranscript = ""
            functionCalls.forEach(execute)

        case let .error(message):
            Logger.realtime.error("Server error: \(message, privacy: .public)")
            lastError = .connectionFailed(message)
            HapticManager.shared.notification(type: .error)

        case .ignored:
            break
        }
    }

    /// Runs a function call on the backend, then hands the result to the model.
    private func execute(_ call: FunctionCall) {
        Logger.realtime.info("Running function \(call.name, privacy: .public)")

        guard let url = backend.functionExecutionURL else {
            sendFunctionOutput(BackendAPI.errorOutput("Invalid backend URL"), callID: call.callID)
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30
        do {
            request.httpBody = try BackendAPI.functionExecutionBody(for: call)
        } catch {
            sendFunctionOutput(BackendAPI.errorOutput("Failed to encode request"), callID: call.callID)
            return
        }

        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            let output: String
            if let error {
                Logger.realtime.error("Function call failed", error)
                output = BackendAPI.errorOutput(error.localizedDescription)
            } else if let data {
                output = BackendAPI.functionOutput(fromResponse: data)
            } else {
                output = BackendAPI.errorOutput("No response data")
            }
            self?.sendFunctionOutput(output, callID: call.callID)
        }.resume()
    }

    /// Hands a function's output to the model and asks it to carry on.
    private func sendFunctionOutput(_ output: String, callID: String) {
        sendEvent(ClientEvent.functionCallOutput(callID: callID, output: output))
        sendEvent(ClientEvent.createResponse)
        DispatchQueue.main.async {
            HapticManager.shared.impact(style: .medium)
        }
    }
}

// MARK: - RTCPeerConnectionDelegate

extension RealtimeService: RTCPeerConnectionDelegate {
    func peerConnection(_: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {
        Logger.realtime.debug("Signaling state: \(stateChanged.rawValue)")
    }

    func peerConnection(_: RTCPeerConnection, didAdd stream: RTCMediaStream) {
        Logger.realtime.debug("Remote stream added with \(stream.audioTracks.count) audio tracks")
    }

    func peerConnection(_: RTCPeerConnection, didRemove _: RTCMediaStream) {
        Logger.realtime.debug("Remote stream removed")
    }

    func peerConnectionShouldNegotiate(_: RTCPeerConnection) {
        Logger.realtime.debug("Negotiation needed")
    }

    func peerConnection(_: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        Logger.realtime.debug("ICE connection state: \(newState.rawValue)")

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch newState {
            case .connected, .completed:
                if connectionState != .connected {
                    connectionState = .connected
                }
            case .disconnected:
                connectionState = .reconnecting
            case .failed:
                connectionState = .failed("Connection failed")
            default:
                break
            }
        }
    }

    func peerConnection(_: RTCPeerConnection, didChange newState: RTCIceGatheringState) {
        Logger.realtime.debug("ICE gathering state: \(newState.rawValue)")
    }

    func peerConnection(_: RTCPeerConnection, didGenerate _: RTCIceCandidate) {
        Logger.realtime.debug("ICE candidate generated")
    }

    func peerConnection(_: RTCPeerConnection, didRemove _: [RTCIceCandidate]) {
        Logger.realtime.debug("ICE candidates removed")
    }

    func peerConnection(_: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {
        Logger.realtime.debug("Data channel opened: \(dataChannel.label, privacy: .public)")
        if dataChannel.label == "oai-events" {
            dataChannel.delegate = self
            self.dataChannel = dataChannel
        }
    }

    func peerConnection(_: RTCPeerConnection, didChange state: RTCPeerConnectionState) {
        Logger.realtime.debug("Peer connection state: \(state.rawValue)")

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch state {
            case .connected:
                connectionState = .connected
            case .disconnected, .failed:
                connectionState = .failed("Disconnected")
            case .closed:
                connectionState = .disconnected
            default:
                break
            }
        }
    }
}

// MARK: - RTCDataChannelDelegate

extension RealtimeService: RTCDataChannelDelegate {
    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        Logger.realtime.debug("Data channel state: \(dataChannel.readyState.rawValue)")
    }

    func dataChannel(_: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        guard !buffer.isBinary, let event = ServerEvent(data: buffer.data) else { return }
        Logger.realtime.debug("Received \(String(describing: event))")

        DispatchQueue.main.async { [weak self] in
            self?.handle(event)
        }
    }
}
