import Foundation
@testable import GPTVoiceCore
import Testing

struct BackendAPITests {
    private func object(_ json: String) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    }

    // MARK: - URLs

    @Test func defaultsToTheLocalDevelopmentServer() {
        #expect(BackendAPI().baseURL == "http://localhost:8000")
        #expect(BackendAPI(baseURL: "https://voice.example.com").baseURL == "https://voice.example.com")
    }

    @Test func sessionURLWithoutOptionsHasNoQuery() throws {
        let url = try #require(BackendAPI().realtimeSessionURL(voice: nil, instructions: nil))
        #expect(url.absoluteString == "http://localhost:8000/api/realtime/session")
    }

    @Test func sessionURLCarriesVoiceAndEncodedInstructions() throws {
        let url = try #require(
            BackendAPI().realtimeSessionURL(voice: "nova", instructions: "Be brief & friendly")
        )
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))

        #expect(components.path == "/api/realtime/session")
        #expect(components.queryItems == [
            URLQueryItem(name: "voice", value: "nova"),
            URLQueryItem(name: "instructions", value: "Be brief & friendly"),
        ])
        #expect(url.absoluteString.contains("Be%20brief%20%26%20friendly"))
    }

    @Test func functionExecutionURL() {
        #expect(BackendAPI(baseURL: "https://voice.example.com").functionExecutionURL?.absoluteString
            == "https://voice.example.com/api/ghl/execute")
    }

    // MARK: - Function execution

    @Test func functionExecutionBodyMatchesTheBackendModel() throws {
        let call = FunctionCall(callID: "call_9", name: "send_sms", arguments: ["contact_id": "c1"])

        let body = try JSONSerialization.jsonObject(with: BackendAPI.functionExecutionBody(for: call))

        #expect(NSDictionary(dictionary: try #require(body as? [String: Any])).isEqual(to: [
            "function_name": "send_sms",
            "arguments": ["contact_id": "c1"],
            "call_id": "call_9",
        ]))
    }

    @Test func successfulCallsHandTheResultToTheModel() throws {
        let response = #"{"success":true,"call_id":"call_1","result":{"success":true,"count":1}}"#

        let output = BackendAPI.functionOutput(fromResponse: Data(response.utf8))

        #expect(NSDictionary(dictionary: try object(output)).isEqual(to: ["success": true, "count": 1]))
    }

    @Test(arguments: [
        (#"{"success":false,"call_id":"call_1","error":"'contact_id'"}"#, "'contact_id'"),
        (#"{"detail":"GoHighLevel is not configured"}"#, "Unknown error"),
        (#"{"success":true}"#, "Unknown error"),
        ("<html>Bad Gateway</html>", "Invalid response format"),
        (#"["not","an","object"]"#, "Invalid response format"),
    ])
    func failuresAreReportedAsErrors(response: String, message: String) throws {
        let output = BackendAPI.functionOutput(fromResponse: Data(response.utf8))

        #expect(try object(output)["error"] as? String == message)
    }

    @Test func errorOutputIsValidJSON() throws {
        let output = BackendAPI.errorOutput(#"Quote " and backslash \"#)

        #expect(try object(output)["error"] as? String == #"Quote " and backslash \"#)
    }
}
