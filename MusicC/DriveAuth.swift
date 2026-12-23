import AuthenticationServices
import Combine
import CryptoKit
import Foundation
import Security
import UIKit

/// Đăng nhập Google Drive riêng tư bằng OAuth 2.0 + PKCE, dùng OAuth
/// Client ID loại iOS do chính người dùng tạo trong Google Cloud Console.
/// Không nhúng sẵn client ID, token hay ID thư mục nào trong mã nguồn.
/// Quyền xin duy nhất: drive.readonly (chỉ đọc).
@MainActor
final class DriveAuth: NSObject, ObservableObject {
    @Published var clientID: String {
        didSet { UserDefaults.standard.set(clientID, forKey: Keys.clientID) }
    }
    @Published var isConnected: Bool = false
    @Published var accountEmail: String?
    @Published var isWorking: Bool = false
    @Published var errorMessage: String?

    private var presentationContext = AuthPresentationContext()
    private var authSession: ASWebAuthenticationSession?

    private enum Keys {
        static let clientID = "googleOAuthClientID"
        static let expiry = "googleOAuthExpiry"
        static let email = "googleOAuthEmail"
    }

    override init() {
        clientID = UserDefaults.standard.string(forKey: Keys.clientID) ?? ""
        super.init()
        isConnected = KeychainStore.read(account: "refreshToken") != nil
            || KeychainStore.read(account: "accessToken") != nil
        accountEmail = UserDefaults.standard.string(forKey: Keys.email)
    }

    /// Scheme chuyển hướng suy ra từ Client ID iOS:
    /// "123-abc.apps.googleusercontent.com" -> "com.googleusercontent.apps.123-abc"
    var redirectScheme: String? {
        let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = ".apps.googleusercontent.com"
        guard trimmed.hasSuffix(suffix) else { return nil }
        let prefix = String(trimmed.dropLast(suffix.count))
        guard !prefix.isEmpty else { return nil }
        return "com.googleusercontent.apps." + prefix
    }

    var redirectURI: String? {
        guard let scheme = redirectScheme else { return nil }
        return scheme + ":/oauth2redirect"
    }

    // MARK: Đăng nhập

    func connect() async {
        errorMessage = nil
        let trimmedID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty, let scheme = redirectScheme, let redirectURI = redirectURI else {
            errorMessage = "Hãy nhập OAuth Client ID loại iOS (dạng …apps.googleusercontent.com) trước. Xem hướng dẫn trong README."
            return
        }
        isWorking = true
        defer { isWorking = false }

        let verifier = Self.randomURLSafeString(length: 64)
        let challenge = Self.codeChallenge(for: verifier)

        var components = URLComponents()
        components.scheme = "https"
        components.host = "accounts.google.com"
        components.path = "/o/oauth2/v2/auth"
        components.queryItems = [
            URLQueryItem(name: "client_id", value: trimmedID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "https://www.googleapis.com/auth/drive.readonly"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent")
        ]
        guard let authURL = components.url else {
            errorMessage = "Không tạo được địa chỉ đăng nhập Google."
            return
        }

        do {
            let callbackURL = try await startWebAuth(url: authURL, scheme: scheme)
            guard let code = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "code" })?.value else {
                throw MusicCError.message("Google không trả về mã đăng nhập.")
            }
            try await exchangeCode(code, verifier: verifier, redirectURI: redirectURI)
            isConnected = true
            await fetchAccountEmail()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func startWebAuth(url: URL, scheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: scheme
            ) { callbackURL, error in
                if let callbackURL = callbackURL {
                    continuation.resume(returning: callbackURL)
                } else if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(
                        throwing: MusicCError.message("Đăng nhập Google bị hủy.")
                    )
                }
            }
            session.presentationContextProvider = presentationContext
            session.prefersEphemeralWebBrowserSession = false
            authSession = session
            if !session.start() {
                continuation.resume(
                    throwing: MusicCError.message("Không mở được trang đăng nhập Google.")
                )
            }
        }
    }

    func disconnect() {
        KeychainStore.delete(account: "accessToken")
        KeychainStore.delete(account: "refreshToken")
        UserDefaults.standard.removeObject(forKey: Keys.expiry)
        UserDefaults.standard.removeObject(forKey: Keys.email)
        isConnected = false
        accountEmail = nil
    }

    // MARK: Token

    private struct TokenResponse: Decodable {
        var accessToken: String
        var refreshToken: String?
        var expiresIn: Double?

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
            case expiresIn = "expires_in"
        }
    }

    private func exchangeCode(_ code: String, verifier: String, redirectURI: String) async throws {
        let response = try await postTokenRequest(form: [
            "code": code,
            "client_id": clientID.trimmingCharacters(in: .whitespacesAndNewlines),
            "redirect_uri": redirectURI,
            "grant_type": "authorization_code",
            "code_verifier": verifier
        ])
        storeTokens(response)
    }

    private func refreshAccessToken() async throws -> String {
        guard let refreshToken = KeychainStore.read(account: "refreshToken") else {
            throw MusicCError.message("Phiên đăng nhập Drive đã hết hạn, hãy đăng nhập lại.")
        }
        let response = try await postTokenRequest(form: [
            "client_id": clientID.trimmingCharacters(in: .whitespacesAndNewlines),
            "refresh_token": refreshToken,
            "grant_type": "refresh_token"
        ])
        storeTokens(response)
        return response.accessToken
    }

    private func storeTokens(_ response: TokenResponse) {
        KeychainStore.save(response.accessToken, account: "accessToken")
        if let refreshToken = response.refreshToken {
            KeychainStore.save(refreshToken, account: "refreshToken")
        }
        let expiry = Date().addingTimeInterval(response.expiresIn ?? 3600)
        UserDefaults.standard.set(expiry.timeIntervalSince1970, forKey: Keys.expiry)
    }

    private func postTokenRequest(form: [String: String]) async throws -> TokenResponse {
        guard let url = URL(string: "https://oauth2.googleapis.com/token") else {
            throw MusicCError.message("Địa chỉ máy chủ token không hợp lệ.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.formEncode(form).data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw MusicCError.message("Google từ chối đăng nhập (mã \(http.statusCode)). \(body)")
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    /// Access token còn hạn, tự làm mới khi sắp hết hạn.
    func validAccessToken() async throws -> String {
        let expiry = UserDefaults.standard.double(forKey: Keys.expiry)
        if let token = KeychainStore.read(account: "accessToken"),
           expiry > Date().addingTimeInterval(120).timeIntervalSince1970 {
            return token
        }
        return try await refreshAccessToken()
    }

    func authorizedRequest(url: URL) async throws -> URLRequest {
        var request = URLRequest(url: url)
        let token = try await validAccessToken()
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func fetchAccountEmail() async {
        guard let url = URL(string: "https://www.googleapis.com/drive/v3/about?fields=user(emailAddress,displayName)"),
              let request = try? await authorizedRequest(url: url),
              let (data, _) = try? await URLSession.shared.data(for: request) else {
            return
        }
        struct About: Decodable {
            struct User: Decodable { var emailAddress: String? }
            var user: User?
        }
        if let about = try? JSONDecoder().decode(About.self, from: data),
           let email = about.user?.emailAddress {
            accountEmail = email
            UserDefaults.standard.set(email, forKey: Keys.email)
        }
    }

    // MARK: PKCE helpers

    static func randomURLSafeString(length: Int) -> String {
        let characters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var result = ""
        for _ in 0..<length {
            if let character = characters.randomElement() {
                result.append(character)
            }
        }
        return result
    }

    static func codeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func formEncode(_ form: [String: String]) -> String {
        form.map { key, value in
            let encodedKey = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key
            var allowed = CharacterSet.alphanumerics
            allowed.insert(charactersIn: "-._~")
            let encodedValue = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(encodedKey)=\(encodedValue)"
        }
        .joined(separator: "&")
    }
}

final class AuthPresentationContext: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            if let window = scene.windows.first(where: { $0.isKeyWindow }) {
                return window
            }
        }
        return scenes.first?.windows.first ?? UIWindow()
    }
}

// MARK: - Keychain

enum KeychainStore {
    private static let service = "com.choigame4542.musicc"

    static func save(_ value: String, account: String) {
        delete(account: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func read(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
