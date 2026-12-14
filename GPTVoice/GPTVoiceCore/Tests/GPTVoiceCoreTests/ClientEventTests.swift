import Foundation
@testable import GPTVoiceCore
import Testing

struct ClientEventTests {
    @Test func responseControlEvents() {
        #expect(ClientEvent.createResponse["type"] as? String == "response.create")
        #expect(ClientEvent.cancelResponse["type"] as? String == "response.cancel")
        #expect(ClientEvent.clearOutputAudio["type"] as? String == "output_audio_buffer.clear")
    }

    @Test func functionCallOutputIsAConversationItem() throws {
        let event = ClientEvent.functionCallOutput(callID: "call_1", output: #"{"ok":true}"#)

        #expect(JSONSerialization.isValidJSONObject(event))
        #expect(event["type"] as? String == "conversation.item.create")
        let item = try #require(event["item"] as? [String: Any])
        #expect(item["type"] as? String == "function_call_output")
        #expect(item["call_id"] as? String == "call_1")
        #expect(item["output"] as? String == #"{"ok":true}"#)
    }
}
