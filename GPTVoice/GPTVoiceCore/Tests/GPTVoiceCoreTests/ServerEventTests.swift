import Foundation
@testable import GPTVoiceCore
import Testing

struct ServerEventTests {
    private func event(_ json: String) -> ServerEvent? {
        ServerEvent(data: Data(json.utf8))
    }

    @Test(arguments: [
        (#"{"type":"session.created","session":{"id":"sess_1"}}"#, ServerEvent.sessionCreated),
        (#"{"type":"input_audio_buffer.speech_started"}"#, .speechStarted),
        (#"{"type":"input_audio_buffer.speech_stopped"}"#, .speechStopped),
        (#"{"type":"output_audio_buffer.started","response_id":"resp_1"}"#, .assistantAudioStarted),
        (#"{"type":"output_audio_buffer.stopped","response_id":"resp_1"}"#, .assistantAudioStopped),
    ])
    func parsesEventsWithoutPayload(json: String, expected: ServerEvent) {
        #expect(event(json) == expected)
    }

    @Test func parsesTranscripts() {
        #expect(
            event(#"{"type":"conversation.item.input_audio_transcription.completed","transcript":"Book a demo"}"#)
                == .userTranscript("Book a demo")
        )
        #expect(
            event(#"{"type":"response.output_audio_transcript.delta","delta":"Sure, "}"#)
                == .assistantTranscriptDelta("Sure, ")
        )
        #expect(
            event(#"{"type":"response.output_audio_transcript.done","transcript":"Sure, booked."}"#)
                == .assistantTranscriptDone("Sure, booked.")
        )
    }

    @Test func transcriptEventsWithoutTextAreIgnored() {
        #expect(
            event(#"{"type":"response.output_audio_transcript.delta"}"#)
                == .ignored(type: "response.output_audio_transcript.delta")
        )
    }

    /// The beta interface's names, which OpenAI retired in May 2026, no longer match.
    @Test(arguments: ["response.audio_transcript.delta", "response.audio.delta", "response.audio.done"])
    func betaEventNamesAreIgnored(type: String) {
        #expect(event(#"{"type":"\#(type)","delta":"x"}"#) == .ignored(type: type))
    }

    @Test func errorEventsCarryTheServerMessage() {
        #expect(
            event(#"{"type":"error","error":{"type":"invalid_request_error","message":"Bad tool"}}"#)
                == .error(message: "Bad tool")
        )
        #expect(event(#"{"type":"error"}"#) == .error(message: "Unknown error"))
    }

    @Test func unknownEventsAreIgnored() {
        #expect(event(#"{"type":"rate_limits.updated"}"#) == .ignored(type: "rate_limits.updated"))
    }

    @Test(arguments: ["not json", "[1,2,3]", #"{"event":"session.created"}"#, ""])
    func rejectsMessagesThatAreNotTypedObjects(raw: String) {
        #expect(event(raw) == nil)
    }

    @Test func responseDoneWithoutFunctionCalls() {
        let json = #"""
        {"type":"response.done","response":{"output":[
          {"type":"message","role":"assistant","content":[{"type":"audio","transcript":"Hi"}]}
        ]}}
        """#
        #expect(event(json) == .responseDone(functionCalls: []))
    }

    @Test func responseDoneCollectsFunctionCallsInOrder() throws {
        let json = #"""
        {"type":"response.done","response":{"output":[
          {"type":"function_call","call_id":"call_1","name":"search_contacts",
           "arguments":"{\"query\":\"Ada\"}"},
          {"type":"message","role":"assistant","content":[]},
          {"type":"function_call","call_id":"call_2","name":"get_calendars","arguments":"{}"}
        ]}}
        """#

        guard case let .responseDone(calls) = try #require(event(json)) else {
            Issue.record("expected response.done")
            return
        }

        #expect(calls == [
            FunctionCall(callID: "call_1", name: "search_contacts", arguments: ["query": "Ada"]),
            FunctionCall(callID: "call_2", name: "get_calendars", arguments: [:]),
        ])
    }

    @Test func responseDoneSkipsMalformedFunctionCalls() {
        let json = #"""
        {"type":"response.done","response":{"output":[
          {"type":"function_call","call_id":"call_1","name":"send_sms","arguments":"not json"},
          {"type":"function_call","name":"send_sms","arguments":"{}"},
          {"type":"function_call","call_id":"call_3","name":"send_sms","arguments":"[1]"}
        ]}}
        """#
        #expect(event(json) == .responseDone(functionCalls: []))
    }
}
