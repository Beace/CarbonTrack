import Foundation
import Security

nonisolated enum GarminRegion: String, CaseIterable, Codable, Equatable, Identifiable, Sendable {
    case china = "cn"
    case global = "com"

    var id: String { rawValue }

    var domainSuffix: String {
        switch self {
        case .china: "garmin.cn"
        case .global: "garmin.com"
        }
    }

    var ssoHost: String { "sso.\(domainSuffix)" }
    var diAuthHost: String { "diauth.\(domainSuffix)" }
    var connectAPIHost: String { "connectapi.\(domainSuffix)" }
    var personalAPIHost: String { "personal.connectapi.\(domainSuffix)" }
    var connectWebOrigin: String { "https://connect.\(domainSuffix)" }
    var mobileIntegrationServiceURL: String { "https://mobile.integration.\(domainSuffix)/gcm/android" }

    func baseGateway(usePersonalAPI: Bool) -> String {
        usePersonalAPI ? "https://\(personalAPIHost)" : "https://\(connectAPIHost)"
    }

    var shortBadgeCode: String {
        switch self {
        case .china: "CN"
        case .global: "GLOBAL"
        }
    }

    var displayName: String {
        switch self {
        case .china: tr("佳明中国", "Garmin China")
        case .global: tr("佳明海外", "Garmin Global")
        }
    }

    var pickerTitle: String {
        switch self {
        case .china: tr("中国区 · garmin.cn", "China · garmin.cn")
        case .global: tr("海外区 · garmin.com", "Global · garmin.com")
        }
    }

    var authSubtitle: String {
        switch self {
        case .china: tr("佳明中国官方安全授权", "Garmin China Official SSO")
        case .global: tr("佳明海外官方安全授权", "Garmin Global Official SSO")
        }
    }
}

enum GarminCNAuthMethod: String, Codable, Equatable, Sendable {
    case diOAuth2
    case oauth1Preauthorized
    case personalAPIKey
    case manualBearer
}

struct GarminCNSession: Codable, Equatable, Sendable {
    var region: GarminRegion = .china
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

    init(
        region: GarminRegion = .china,
        authMethod: GarminCNAuthMethod,
        accessToken: String,
        refreshToken: String? = nil,
        expiresAt: Date? = nil,
        clientID: String? = nil,
        oauth1Token: String? = nil,
        oauth1TokenSecret: String? = nil,
        consumerKey: String? = nil,
        consumerSecret: String? = nil,
        personalAPIKey: String? = nil,
        displayName: String? = nil,
        fullName: String? = nil,
        avatarURL: String? = nil,
        userProfilePk: Int? = nil,
        userLevel: Int? = nil,
        userPoint: Int? = nil,
        levelPointThreshold: Int? = nil,
        levelUpdateDate: String? = nil
    ) {
        self.region = region
        self.authMethod = authMethod
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.clientID = clientID
        self.oauth1Token = oauth1Token
        self.oauth1TokenSecret = oauth1TokenSecret
        self.consumerKey = consumerKey
        self.consumerSecret = consumerSecret
        self.personalAPIKey = personalAPIKey
        self.displayName = displayName
        self.fullName = fullName
        self.avatarURL = avatarURL
        self.userProfilePk = userProfilePk
        self.userLevel = userLevel
        self.userPoint = userPoint
        self.levelPointThreshold = levelPointThreshold
        self.levelUpdateDate = levelUpdateDate
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.region = try c.decodeIfPresent(GarminRegion.self, forKey: .region) ?? .china
        self.authMethod = try c.decode(GarminCNAuthMethod.self, forKey: .authMethod)
        self.accessToken = try c.decode(String.self, forKey: .accessToken)
        self.refreshToken = try c.decodeIfPresent(String.self, forKey: .refreshToken)
        self.expiresAt = try c.decodeIfPresent(Date.self, forKey: .expiresAt)
        self.clientID = try c.decodeIfPresent(String.self, forKey: .clientID)
        self.oauth1Token = try c.decodeIfPresent(String.self, forKey: .oauth1Token)
        self.oauth1TokenSecret = try c.decodeIfPresent(String.self, forKey: .oauth1TokenSecret)
        self.consumerKey = try c.decodeIfPresent(String.self, forKey: .consumerKey)
        self.consumerSecret = try c.decodeIfPresent(String.self, forKey: .consumerSecret)
        self.personalAPIKey = try c.decodeIfPresent(String.self, forKey: .personalAPIKey)
        self.displayName = try c.decodeIfPresent(String.self, forKey: .displayName)
        self.fullName = try c.decodeIfPresent(String.self, forKey: .fullName)
        self.avatarURL = try c.decodeIfPresent(String.self, forKey: .avatarURL)
        self.userProfilePk = try c.decodeIfPresent(Int.self, forKey: .userProfilePk)
        self.userLevel = try c.decodeIfPresent(Int.self, forKey: .userLevel)
        self.userPoint = try c.decodeIfPresent(Int.self, forKey: .userPoint)
        self.levelPointThreshold = try c.decodeIfPresent(Int.self, forKey: .levelPointThreshold)
        self.levelUpdateDate = try c.decodeIfPresent(String.self, forKey: .levelUpdateDate)
    }

    var isAccessTokenExpired: Bool {
        guard let expiresAt else { return false }
        return Date().addingTimeInterval(240) >= expiresAt
    }

    var usePersonalAPIGateway: Bool {
        authMethod == .personalAPIKey
    }

    var apiGateway: String {
        region.baseGateway(usePersonalAPI: usePersonalAPIGateway)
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
