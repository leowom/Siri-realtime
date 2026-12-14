import Foundation

/// The app's backend: it receives the WebRTC offer and runs the model's function calls.
public struct BackendAPI {
    public static let defaultBaseURL = "http://localhost:8000"

    public let baseURL: String

    /// - Parameter baseURL: The `BackendURL` value from Info.plist. `nil` means the local
    ///   development server.
    public init(baseURL: String? = nil) {
        self.baseURL = baseURL ?? Self.defaultBaseURL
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
        return String(decoding: data, as: UTF8.self)
    }
}
