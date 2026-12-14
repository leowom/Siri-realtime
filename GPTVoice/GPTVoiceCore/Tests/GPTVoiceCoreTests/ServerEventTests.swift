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

    /// One turn as the GA interface sends it over WebRTC, with every field OpenAI includes.
    private static let conversationTurn = [
        #"""
        {"type":"session.created","event_id":"event_1","session":{"type":"realtime",
         "object":"realtime.session","id":"sess_1","model":"gpt-realtime-2.1"}}
        """#,
        #"""
        {"type":"input_audio_buffer.speech_started","event_id":"event_2",
         "audio_start_ms":1000,"item_id":"item_1"}
        """#,
        #"""
        {"type":"input_audio_buffer.speech_stopped","event_id":"event_3",
         "audio_end_ms":2600,"item_id":"item_1"}
        """#,
        #"""
        {"type":"conversation.item.input_audio_transcription.completed","event_id":"event_4",
         "item_id":"item_1","content_index":0,"transcript":"Book Ada for Thursday.",
         "usage":{"type":"duration","seconds":2}}
        """#,
        #"""
        {"type":"response.output_audio_transcript.delta","event_id":"event_5","response_id":"resp_1",
         "item_id":"item_2","output_index":0,"content_index":0,"delta":"Booked "}
        """#,
        #"""
        {"type":"output_audio_buffer.started","event_id":"event_6","response_id":"resp_1"}
        """#,
        #"""
        {"type":"response.output_audio_transcript.done","event_id":"event_7","response_id":"resp_1",
         "item_id":"item_2","output_index":0,"content_index":0,"transcript":"Booked for Thursday."}
        """#,
        #"""
        {"type":"response.done","event_id":"event_8","response":{"object":"realtime.response",
         "id":"resp_1","status":"completed","output":[{"type":"function_call","id":"item_3",
         "object":"realtime.item","status":"completed","name":"book_appointment","call_id":"call_1",
         "arguments":"{\"contact_id\":\"c1\"}"}]}}
        """#,
        #"""
        {"type":"output_audio_buffer.stopped","event_id":"event_9","response_id":"resp_1"}
        """#,
        #"""
        {"type":"error","event_id":"event_10","error":{"type":"invalid_request_error",
         "code":"invalid_value","message":"Unknown voice.","param":"session.audio.output.voice",
         "event_id":null}}
        """#,
    ]

    @Test func parsesAConversationTurn() {
        #expect(Self.conversationTurn.map(event) == [
            .sessionCreated,
            .speechStarted,
            .speechStopped,
            .userTranscript("Book Ada for Thursday."),
            .assistantTranscriptDelta("Booked "),
            .assistantAudioStarted,
            .assistantTranscriptDone("Booked for Thursday."),
            .responseDone(functionCalls: [
                FunctionCall(callID: "call_1", name: "book_appointment", arguments: ["contact_id": "c1"]),
            ]),
            .assistantAudioStopped,
            .error(message: "Unknown voice."),
        ])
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
