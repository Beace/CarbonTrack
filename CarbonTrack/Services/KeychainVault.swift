import Foundation
import Security

enum GarminCNAuthMethod: String, Codable, Equatable, Sendable {
    case diOAuth2
    case oauth1Preauthorized
    case personalAPIKey
    case manualBearer
}

struct GarminCNSession: Codable, Equatable, Sendable {
    var authMethod: GarminCNAuthMethod
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date?
    var clientID: String?
    var oauth1Token: String?
    var oauth1TokenSecret: String?
    var consumerKey: String?
    var consumerSecret: String?
    var personalAPIKey: String?
    var displayName: String?
    var fullName: String?
    var avatarURL: String? = nil
    var userProfilePk: Int? = nil
    var userLevel: Int? = nil
    var userPoint: Int? = nil
    var levelPointThreshold: Int? = nil
    var levelUpdateDate: String? = nil

    var isAccessTokenExpired: Bool {
        guard let expiresAt else { return false }
        return Date().addingTimeInterval(240) >= expiresAt
    }

    var usePersonalAPIGateway: Bool {
        authMethod == .personalAPIKey
    }
}

enum KeychainVault {
    private static var service: String {
        "\(Bundle.main.bundleIdentifier ?? "com.beace.carbontrack").garmincn"
    }
    private static let account = "primary_session_v1"

    static func loadSession() -> GarminCNSession? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(GarminCNSession.self, from: data)
    }

    static func saveSession(_ session: GarminCNSession) throws {
        let data = try JSONEncoder().encode(session)
        deleteSession()

        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw GarminCNError.keychainFailure(status)
        }
    }

    static func deleteSession() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
