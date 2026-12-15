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

    /// An unset `BACKEND_URL` build setting reaches the app as an empty string.
    @Test(arguments: ["", "   "])
    func blankBaseURLMeansTheLocalDevelopmentServer(baseURL: String) {
        #expect(BackendAPI(baseURL: baseURL).baseURL == "http://localhost:8000")
    }

    @Test func trailingSlashesAreDropped() throws {
        let url = try #require(
            BackendAPI(baseURL: "https://voice.example.com/").realtimeSessionURL(voice: nil, instructions: nil)
        )
        #expect(url.absoluteString == "https://voice.example.com/api/realtime/session")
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

    // MARK: - Session handshake

    @Test func sessionRequestPostsTheOfferAsSDP() throws {
        let offer = "v=0\r\no=- 4611731400430051336 2 IN IP4 127.0.0.1\r\ns=-\r\nt=0 0\r\n"

        let request = try #require(
            BackendAPI(baseURL: "https://voice.example.com")
                .realtimeSessionRequest(offerSDP: offer, voice: "marin", instructions: nil)
        )

        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://voice.example.com/api/realtime/session?voice=marin")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/sdp")
        #expect(request.httpBody == Data(offer.utf8))
        #expect(request.timeoutInterval == 30)
    }

    @Test(arguments: [200, 201])
    func answerIsTheBodyOfASuccessfulReply(statusCode: Int) throws {
        let answer = "v=0\r\no=- 7398151735217466387 1 IN IP4 0.0.0.0\r\ns=-\r\n"

        #expect(try BackendAPI.answerSDP(statusCode: statusCode, body: Data(answer.utf8)) == answer)
    }

    @Test func backendErrorsCarryTheStatusCode() {
        let detail = Data(#"{"detail":"OpenAI did not accept the call"}"#.utf8)

        #expect(throws: BackendAPI.SessionError.serverError(statusCode: 502)) {
            try BackendAPI.answerSDP(statusCode: 502, body: detail)
        }
        #expect(BackendAPI.SessionError.serverError(statusCode: 502).localizedDescription == "Server error: 502")
    }

    @Test(arguments: [nil, Data(), Data(#"{"detail":"Not Found"}"#.utf8)])
    func repliesWithoutAnSDPAnswerAreRejected(body: Data?) {
        #expect(throws: BackendAPI.SessionError.invalidAnswer) {
            try BackendAPI.answerSDP(statusCode: 201, body: body)
        }
    }

    // MARK: - Function execution

    @Test func functionExecutionURL() {
        #expect(BackendAPI(baseURL: "https://voice.example.com").functionExecutionURL?.absoluteString
            == "https://voice.example.com/api/ghl/execute")
    }

    @Test func functionExecutionBodyMatchesTheBackendModel() throws {
        let call = FunctionCall(callID: "call_9", name: "send_sms", arguments: ["contact_id": "c1"])

        let body = try JSONSerialization.jsonObject(with: BackendAPI.functionExecutionBody(for: call))

        #expect(try NSDictionary(dictionary: #require(body as? [String: Any])).isEqual(to: [
            "function_name": "send_sms",
            "arguments": ["contact_id": "c1"],
            "call_id": "call_9",
        ]))
    }

    @Test func successfulCallsHandTheResultToTheModel() throws {
        let response = #"{"success":true,"call_id":"call_1","result":{"success":true,"count":1}}"#

        let output = BackendAPI.functionOutput(fromResponse: Data(response.utf8))

        #expect(try NSDictionary(dictionary: object(output)).isEqual(to: ["success": true, "count": 1]))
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
