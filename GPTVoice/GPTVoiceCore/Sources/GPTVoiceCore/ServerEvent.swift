import Foundation

/// A server event from the OpenAI Realtime API, received on the `oai-events` data channel and
/// reduced to what the app reacts to.
public enum ServerEvent: Equatable {
    /// The session is live (`session.created`).
    case sessionCreated
    /// Server-side voice activity detection heard the user start talking
    /// (`input_audio_buffer.speech_started`).
    case speechStarted
    /// The user stopped talking (`input_audio_buffer.speech_stopped`).
    case speechStopped
    /// What the user said, transcribed
    /// (`conversation.item.input_audio_transcription.completed`).
    case userTranscript(String)
    /// The next piece of the assistant's reply, as text
    /// (`response.output_audio_transcript.delta`).
    case assistantTranscriptDelta(String)
    /// The assistant's whole reply, as text (`response.output_audio_transcript.done`).
    case assistantTranscriptDone(String)
    /// Reply audio started streaming to the app (`output_audio_buffer.started`). Over WebRTC the
    /// audio itself arrives on the media track, not as data-channel events.
    case assistantAudioStarted
    /// All the reply audio has been sent (`output_audio_buffer.stopped`).
    case assistantAudioStopped
    /// The response is complete, with the function calls the model made, if any
    /// (`response.done`).
    case responseDone(functionCalls: [FunctionCall])
    /// The server reported an error (`error`).
    case error(message: String)
    /// Any other event, or a known one missing the field the app needs. The app ignores it.
    case ignored(type: String)
}

public extension ServerEvent {
    /// Parses a data-channel message. Returns `nil` unless it is a JSON object with a `type`.
    init?(data: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        self.init(json: object)
    }

    /// Parses a decoded event. Returns `nil` if it has no `type`.
    init?(json: [String: Any]) {
        guard let type = json["type"] as? String else { return nil }

        switch type {
        case "session.created":
            self = .sessionCreated
        case "input_audio_buffer.speech_started":
            self = .speechStarted
        case "input_audio_buffer.speech_stopped":
            self = .speechStopped
        case "conversation.item.input_audio_transcription.completed":
            self = Self.text(json["transcript"], type: type, as: Self.userTranscript)
        case "response.output_audio_transcript.delta":
            self = Self.text(json["delta"], type: type, as: Self.assistantTranscriptDelta)
        case "response.output_audio_transcript.done":
            self = Self.text(json["transcript"], type: type, as: Self.assistantTranscriptDone)
        case "output_audio_buffer.started":
            self = .assistantAudioStarted
        case "output_audio_buffer.stopped":
            self = .assistantAudioStopped
        case "response.done":
            self = .responseDone(functionCalls: FunctionCall.calls(inResponse: json["response"]))
        case "error":
            let message = (json["error"] as? [String: Any])?["message"] as? String
            self = .error(message: message ?? "Unknown error")
        default:
            self = .ignored(type: type)
        }
    }

    private static func text(
        _ value: Any?,
        type: String,
        as event: (String) -> ServerEvent
    ) -> ServerEvent {
        guard let text = value as? String else { return .ignored(type: type) }
        return event(text)
    }
}
