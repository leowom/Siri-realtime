import Foundation

/// The app's backend: it receives the WebRTC offer and runs the model's function calls.
public struct BackendAPI {
    public static let defaultBaseURL = "http://localhost:8000"

    public let baseURL: String

    /// - Parameter baseURL: The `BackendURL` value from Info.plist, which the `BACKEND_URL`
    ///   build setting fills in. `nil` or an empty value means the local development server.
    public init(baseURL: String? = nil) {
        var value = baseURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        while value.hasSuffix("/") {
            value.removeLast()
        }
        self.baseURL = value.isEmpty ? Self.defaultBaseURL : value
    }

    /// Where to `POST` the SDP offer. The backend answers with the SDP answer. The voice and
    /// the custom instructions travel as query parameters.
    public func realtimeSessionURL(voice: String?, instructions: String?) -> URL? {
        guard var components = URLComponents(string: "\(baseURL)/api/realtime/session") else {
            return nil
        }
        let queryItems = [
            voice.map { URLQueryItem(name: "voice", value: $0) },
            instructions.map { URLQueryItem(name: "instructions", value: $0) },
        ].compactMap { $0 }
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        return components.url
    }

    /// The request that hands the app's WebRTC offer to the backend: the SDP itself as an
    /// `application/sdp` body, which is what `POST /api/realtime/session` expects.
    public func realtimeSessionRequest(offerSDP: String, voice: String?, instructions: String?) -> URLRequest? {
        guard let url = realtimeSessionURL(voice: voice, instructions: instructions) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/sdp", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(offerSDP.utf8)
        return request
    }

    /// Reads the SDP answer from the backend's reply to `realtimeSessionRequest`.
    /// - Throws: `SessionError` unless the reply is a 200 or 201 whose body is an SDP answer.
    public static func answerSDP(statusCode: Int, body: Data?) throws -> String {
        guard statusCode == 200 || statusCode == 201 else {
            throw SessionError.serverError(statusCode: statusCode)
        }
        guard let body, let sdp = String(data: body, encoding: .utf8), sdp.hasPrefix("v=") else {
            throw SessionError.invalidAnswer
        }
        return sdp
    }

    /// Why the backend's reply to an offer can't start a session.
    public enum SessionError: LocalizedError, Equatable {
        case serverError(statusCode: Int)
        case invalidAnswer

        public var errorDescription: String? {
            switch self {
            case let .serverError(statusCode): "Server error: \(statusCode)"
            case .invalidAnswer: "Invalid SDP response"
            }
        }
    }

    /// Where to `POST` a function call the model made.
    public var functionExecutionURL: URL? {
        URL(string: "\(baseURL)/api/ghl/execute")
    }

    /// The JSON body for `functionExecutionURL`.
    public static func functionExecutionBody(for call: FunctionCall) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "function_name": call.name,
            "arguments": call.arguments,
            "call_id": call.callID,
        ])
    }

    /// Turns the backend's reply to a function call into the output the model reads: the
    /// `result` as JSON when the call succeeded, otherwise `{"error": ...}`.
    public static func functionOutput(fromResponse data: Data) -> String {
        guard let response = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return errorOutput("Invalid response format")
        }
        if response["success"] as? Bool == true, let result = response["result"] {
            return json(result) ?? errorOutput("Invalid response format")
        }
        return errorOutput(response["error"] as? String ?? "Unknown error")
    }

    /// A function output that reports `message` to the model as an error.
    public static func errorOutput(_ message: String) -> String {
        json(["error": message]) ?? #"{"error":"Unknown error"}"#
    }

    private static func json(_ object: Any) -> String? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object)
        else {
            return nil
        }
        return String(bytes: data, encoding: .utf8)
    }
}
