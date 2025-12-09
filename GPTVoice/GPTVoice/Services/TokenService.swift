import Foundation
import UIKit

/// Service responsible for communicating with the backend to obtain ephemeral tokens.
actor TokenService {
    static let shared = TokenService()

    // MARK: - Configuration

    /// Base URL for the backend API. Change this to your deployed server URL.
    private let baseURL: String

    /// Current cached token and its expiration
    private var cachedToken: String?
    private var tokenExpiresAt: Date?

    // MARK: - Models

    struct TokenRequest: Codable {
        let userId: String?
        let voice: String?
        let instructions: String?

        enum CodingKeys: String, CodingKey {
            case userId = "user_id"
            case voice
            case instructions
        }
    }

    struct TokenResponse: Codable {
        let token: String
        let expiresAt: Int
        let model: String
        let voice: String

        enum CodingKeys: String, CodingKey {
            case token
            case expiresAt = "expires_at"
            case model
            case voice
        }
    }

    struct ConfigResponse: Codable {
        let voices: [String]
        let defaultVoice: String
        let model: String

        enum CodingKeys: String, CodingKey {
            case voices
            case defaultVoice = "default_voice"
            case model
        }
    }

    // MARK: - Errors

    enum TokenError: LocalizedError {
        case invalidURL
        case networkError(Error)
        case serverError(Int, String)
        case decodingError(Error)
        case noToken

        var errorDescription: String? {
            switch self {
            case .invalidURL:
                return "Invalid server URL"
            case .networkError(let error):
                return "Network error: \(error.localizedDescription)"
            case .serverError(let code, let message):
                return "Server error (\(code)): \(message)"
            case .decodingError(let error):
                return "Failed to decode response: \(error.localizedDescription)"
            case .noToken:
                return "No token received from server"
            }
        }
    }

    // MARK: - Initialization

    private init() {
        // Load base URL from configuration or use default
        if let configuredURL = Bundle.main.object(forInfoDictionaryKey: "BackendURL") as? String {
            self.baseURL = configuredURL
        } else {
            // Default to localhost for development
            self.baseURL = "http://localhost:8000"
        }
    }

    // MARK: - Public Methods

    /// Fetches a new ephemeral token from the backend.
    /// - Parameters:
    ///   - voice: Optional voice preference (alloy, echo, fable, onyx, nova, shimmer)
    ///   - instructions: Optional custom instructions for the assistant
    /// - Returns: Ephemeral token string for WebRTC connection
    func getToken(voice: String? = nil, instructions: String? = nil) async throws -> String {
        // Check if we have a valid cached token (with 10 second buffer)
        if let token = cachedToken,
           let expiresAt = tokenExpiresAt,
           expiresAt.timeIntervalSinceNow > 10 {
            return token
        }

        // Request new token
        let tokenResponse = try await requestToken(voice: voice, instructions: instructions)

        // Cache the token
        cachedToken = tokenResponse.token
        tokenExpiresAt = Date(timeIntervalSince1970: TimeInterval(tokenResponse.expiresAt))

        return tokenResponse.token
    }

    /// Fetches available configuration from the backend.
    func getConfig() async throws -> ConfigResponse {
        guard let url = URL(string: "\(baseURL)/api/config") else {
            throw TokenError.invalidURL
        }

        let (data, response) = try await URLSession.shared.data(from: url)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw TokenError.networkError(URLError(.badServerResponse))
        }

        guard httpResponse.statusCode == 200 else {
            let message = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw TokenError.serverError(httpResponse.statusCode, message)
        }

        do {
            return try JSONDecoder().decode(ConfigResponse.self, from: data)
        } catch {
            throw TokenError.decodingError(error)
        }
    }

    /// Invalidates the cached token, forcing a refresh on next request.
    func invalidateToken() {
        cachedToken = nil
        tokenExpiresAt = nil
    }

    // MARK: - Private Methods

    private func requestToken(voice: String?, instructions: String?) async throws -> TokenResponse {
        guard let url = URL(string: "\(baseURL)/api/realtime/token") else {
            throw TokenError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        // Get device identifier for user_id (optional)
        let userId = UIDevice.current.identifierForVendor?.uuidString

        let tokenRequest = TokenRequest(
            userId: userId,
            voice: voice,
            instructions: instructions
        )

        request.httpBody = try JSONEncoder().encode(tokenRequest)

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw TokenError.networkError(error)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw TokenError.networkError(URLError(.badServerResponse))
        }

        guard httpResponse.statusCode == 200 else {
            let message = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw TokenError.serverError(httpResponse.statusCode, message)
        }

        do {
            return try JSONDecoder().decode(TokenResponse.self, from: data)
        } catch {
            throw TokenError.decodingError(error)
        }
    }
}
