/// Events the app sends to the OpenAI Realtime API over the `oai-events` data channel.
public enum ClientEvent {
    /// Asks the model to respond (`response.create`).
    public static var createResponse: [String: Any] {
        ["type": "response.create"]
    }

    /// Stops the reply in progress (`response.cancel`).
    public static var cancelResponse: [String: Any] {
        ["type": "response.cancel"]
    }

    /// Hands a function's result back to the model. Send `createResponse` afterwards so the
    /// model can use it.
    public static func functionCallOutput(callID: String, output: String) -> [String: Any] {
        [
            "type": "conversation.item.create",
            "item": [
                "type": "function_call_output",
                "call_id": callID,
                "output": output,
            ],
        ]
    }
}
