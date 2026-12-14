import Foundation

/// A function the model asked the app to run, taken from a `response.done` event.
public struct FunctionCall {
    /// Identifies the call. The result goes back to the model with the same id.
    public let callID: String
    public let name: String
    /// The arguments the model chose, decoded from the JSON string it sent.
    public let arguments: [String: Any]

    public init(callID: String, name: String, arguments: [String: Any]) {
        self.callID = callID
        self.name = name
        self.arguments = arguments
    }
}

extension FunctionCall: Equatable {
    public static func == (lhs: FunctionCall, rhs: FunctionCall) -> Bool {
        lhs.callID == rhs.callID
            && lhs.name == rhs.name
            && NSDictionary(dictionary: lhs.arguments).isEqual(to: rhs.arguments)
    }
}

extension FunctionCall {
    /// The function calls in the `response` object of a `response.done` event, in order.
    ///
    /// Output items that are not function calls, or whose `arguments` string is not a JSON
    /// object, are skipped.
    static func calls(inResponse response: Any?) -> [FunctionCall] {
        guard let response = response as? [String: Any],
              let output = response["output"] as? [[String: Any]]
        else {
            return []
        }
        return output.compactMap(FunctionCall.init(outputItem:))
    }

    init?(outputItem item: [String: Any]) {
        guard item["type"] as? String == "function_call",
              let callID = item["call_id"] as? String,
              let name = item["name"] as? String,
              let argumentsJSON = item["arguments"] as? String,
              let data = argumentsJSON.data(using: .utf8),
              let arguments = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return nil
        }
        self.init(callID: callID, name: name, arguments: arguments)
    }
}
