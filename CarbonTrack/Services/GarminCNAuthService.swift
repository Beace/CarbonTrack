import CryptoKit
import Foundation
import os

enum GarminCNError: LocalizedError, Sendable {
    case invalidTicket
    case authenticationFailed(String)
    case sessionExpired
    case invalidResponse(Int, String)
    case keychainFailure(OSStatus)

    var errorDescription: String? {
        switch self {
        case .invalidTicket:
            tr(
                "未能从佳明登录响应中提取有效的 ST 服务票据，请重试。",
                "Could not extract a valid ST service ticket from the Garmin login response. Please try again."
            )
        case .authenticationFailed(let detail):
            tr("佳明认证失败：\(detail)", "Garmin authentication failed: \(detail)")
        case .sessionExpired:
            tr("佳明登录凭证已过期，请重新连接账号。", "Garmin session expired. Please sign in again.")
        case .invalidResponse(let code, let detail):
            tr("佳明接口返回异常 (HTTP \(code))：\(detail)", "Garmin API error (HTTP \(code)): \(detail)")
        case .keychainFailure(let status):
            tr("iOS 钥匙串保存凭证失败 (错误码 \(status))。", "Failed saving credentials to iOS Keychain (OSStatus \(status)).")
        }
    }
}

/// Dual-Region Garmin China (`garmin.cn`) & Garmin Global (`garmin.com`) Authentication & Token Refresh Service.
/// Supports:
/// 1. 2026 DI-OAuth2 Mobile Service Ticket exchange (`diauth.garmin.{cn|com}/di-oauth2-service/oauth/token`)
/// 2. OAuth 1.0a Preauthorized -> OAuth 2.0 exchange fallback (`connectapi.garmin.{cn|com}/oauth-service/...`)
/// 3. Official Garmin Connect Personal API Key exchange (`personal.connectapi.garmin.{cn|com}`)
/// 4. Direct Bearer Access Token import
enum GarminCNAuthService {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.beace.carbontrack", category: "GarminAuth")

    // Official SSO entry URLs for WKWebView interactive login (`sso.garmin.cn` & `sso.garmin.com`)
    nonisolated static func mobileSSOLoginURL(
        isDark: Bool,
        region: GarminRegion = .china,
        language: CarbonLanguage = CarbonLanguageController.current
    ) -> URL {
        let clientID = isDark ? "GCM_ANDROID_DARK" : "GCM_ANDROID_LIGHT"
        let localeCode = language.ssoLocaleCode
        let service = region.mobileIntegrationServiceURL
        return URL(
            string: "https://\(region.ssoHost)/mobile/sso/\(localeCode)/sign-in?clientId=\(clientID)&service=\(service)"
        )!
    }

    nonisolated static var embedSSOLoginURL: URL {
        embedSSOLoginURL(region: .china)
    }

    nonisolated static func embedSSOLoginURL(
        region: GarminRegion,
        language: CarbonLanguage = CarbonLanguageController.current
    ) -> URL {
        let host = region.ssoHost
        let localeCode = language.ssoLocaleCode
        let embedEncoded = "https%3A%2F%2F\(host)%2Fsso%2Fembed"
        let gauthEncoded = "https%3A%2F%2F\(host)%2Fsso"
        return URL(
            string: "https://\(host)/sso/signin?service=\(embedEncoded)&gauthHost=\(gauthEncoded)&source=\(embedEncoded)&redirectAfterAccountLoginUrl=\(embedEncoded)&redirectAfterAccountCreationUrl=\(embedEncoded)&clientId=GarminConnect&locale=\(localeCode)&id=gauth-widget&consumeServiceTicket=false"
        )!
    }

    private static let diClientIDs = [
        "GARMIN_CONNECT_MOBILE_ANDROID_DI_2025Q2",
        "GARMIN_CONNECT_MOBILE_ANDROID_DI",
        "GARMIN_CONNECT_MOBILE_IOS_DI",
    ]

    nonisolated static func diGrantTypes(for region: GarminRegion) -> [String] {
        let primary = "https://\(region.connectAPIHost)/di-oauth2-service/oauth/grant/service_ticket"
        let alternate = region == .china
            ? "https://connectapi.garmin.com/di-oauth2-service/oauth/grant/service_ticket"
            : "https://connectapi.garmin.cn/di-oauth2-service/oauth/grant/service_ticket"
        return [primary, alternate]
    }

    private static var configuredOAuth1ConsumerKey: String? {
        let env = ProcessInfo.processInfo.environment["GARMIN_OAUTH1_CONSUMER_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (env?.isEmpty == false) ? env : nil
    }

    private static var configuredOAuth1ConsumerSecret: String? {
        let env = ProcessInfo.processInfo.environment["GARMIN_OAUTH1_CONSUMER_SECRET"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (env?.isEmpty == false) ? env : nil
    }

    // MARK: - Service Ticket Extraction

    nonisolated static func extractServiceTicket(from rawText: String) -> String? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("ST-"), !trimmed.contains(" "), !trimmed.contains("&") {
            return trimmed
        }
        let pattern = #"ST-[A-Za-z0-9\-_]+"#
        guard let range = trimmed.range(of: pattern, options: .regularExpression) else {
            return nil
        }
        return String(trimmed[range])
    }

    // MARK: - Exchange `ST-...` Ticket -> `GarminCNSession`

    static func exchangeServiceTicket(
        _ rawTicket: String,
        region: GarminRegion = .china
    ) async throws -> GarminCNSession {
        guard let ticket = extractServiceTicket(from: rawTicket) else {
            throw GarminCNError.invalidTicket
        }
        logger.info("Exchanging Garmin (\(region.domainSuffix, privacy: .public)) service ticket (prefix ST-)")

        var lastErrorDetail = tr("未知错误", "Unknown error")

        // 1. Primary path: 2026 DI-OAuth2 token exchange on `diauth.garmin.{cn|com}`
        for clientID in diClientIDs {
            for grantType in diGrantTypes(for: region) {
                do {
                    let session = try await exchangeViaDIOAuth2(
                        ticket: ticket,
                        clientID: clientID,
                        grantType: grantType,
                        region: region
                    )
                    logger.info("Garmin (\(region.domainSuffix, privacy: .public)) DI-OAuth2 exchange succeeded with client \(clientID, privacy: .public)")
                    return session
                } catch {
                    lastErrorDetail = error.localizedDescription
                }
            }
        }

        // 2. Automatic fallback: OAuth 1.0a Preauthorized -> OAuth 2.0 exchange on `connectapi.garmin.{cn|com}`
        do {
            let session = try await exchangeViaOAuth1Preauthorized(ticket: ticket, region: region)
            logger.info("Garmin (\(region.domainSuffix, privacy: .public)) OAuth1->OAuth2 fallback exchange succeeded")
            return session
        } catch {
            logger.error("Garmin (\(region.domainSuffix, privacy: .public)) ticket exchange failed across DI-OAuth2 and OAuth1: \(error.localizedDescription, privacy: .public)")
            throw GarminCNError.authenticationFailed("\(lastErrorDetail) | \(error.localizedDescription)")
        }
    }

    // MARK: - Official Personal API Key Exchange

    static func exchangePersonalAPIKey(
        _ apiKey: String,
        region: GarminRegion = .china
    ) async throws -> GarminCNSession {
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanKey.isEmpty else {
            throw GarminCNError.authenticationFailed(tr("Personal API Key 不能为空", "Personal API Key cannot be empty"))
        }

        let endpoint = URL(string: "https://\(region.personalAPIHost)/personalapitoken-service/personal-api/personal-api-key/token")!
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("ApiKey \(cleanKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20

        let (data, response) = try await URLSession.shared.data(for: request)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = (json["access_token"] as? String) ?? (json["accessToken"] as? String),
              !token.isEmpty
        else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw GarminCNError.authenticationFailed("Personal API Key (HTTP \(statusCode)) \(body.prefix(120))")
        }

        let expiresIn = (json["expires_in"] as? Double) ?? (json["expiresIn"] as? Double) ?? 3600
        return GarminCNSession(
            region: region,
            authMethod: .personalAPIKey,
            accessToken: token,
            refreshToken: nil,
            expiresAt: Date().addingTimeInterval(expiresIn),
            personalAPIKey: cleanKey
        )
    }

    // MARK: - Ensure Valid Session / Auto-Refresh

    static func ensureValidSession(_ session: GarminCNSession) async throws -> GarminCNSession {
        guard session.isAccessTokenExpired else {
            return session
        }
        logger.info("Refreshing expiring Garmin (\(session.region.domainSuffix, privacy: .public)) access token (method: \(session.authMethod.rawValue, privacy: .public))")

        switch session.authMethod {
        case .diOAuth2:
            guard let refreshToken = session.refreshToken, !refreshToken.isEmpty else {
                throw GarminCNError.sessionExpired
            }
            let clientID = session.clientID ?? diClientIDs[0]
            var refreshed = try await refreshDIOAuth2Token(
                refreshToken: refreshToken,
                clientID: clientID,
                region: session.region
            )
            copyCachedProfileMetadata(from: session, to: &refreshed)
            return refreshed

        case .oauth1Preauthorized:
            guard let o1Token = session.oauth1Token,
                  let o1Secret = session.oauth1TokenSecret
            else {
                throw GarminCNError.sessionExpired
            }
            let resolvedConsumer: (key: String, secret: String)? = if let k = session.consumerKey, let s = session.consumerSecret, !k.isEmpty, !s.isEmpty {
                (k, s)
            } else {
                await fetchOAuth1ConsumerCredentials()
            }
            guard let resolvedConsumer else {
                throw GarminCNError.sessionExpired
            }
            var refreshed = try await exchangeOAuth1ForOAuth2(
                oauth1Token: o1Token,
                oauth1Secret: o1Secret,
                consumerKey: resolvedConsumer.key,
                consumerSecret: resolvedConsumer.secret,
                region: session.region
            )
            copyCachedProfileMetadata(from: session, to: &refreshed)
            return refreshed

        case .personalAPIKey:
            guard let apiKey = session.personalAPIKey else {
                throw GarminCNError.sessionExpired
            }
            var refreshed = try await exchangePersonalAPIKey(apiKey, region: session.region)
            copyCachedProfileMetadata(from: session, to: &refreshed)
            return refreshed

        case .manualBearer:
            return session
        }
    }

    private static func copyCachedProfileMetadata(from source: GarminCNSession, to target: inout GarminCNSession) {
        target.region = source.region
        target.displayName = source.displayName
        target.fullName = source.fullName
        target.avatarURL = source.avatarURL
        target.userProfilePk = source.userProfilePk
        target.userLevel = source.userLevel
        target.userPoint = source.userPoint
        target.levelPointThreshold = source.levelPointThreshold
        target.levelUpdateDate = source.levelUpdateDate
    }

    // MARK: - DI-OAuth2 Implementation (`diauth.garmin.{cn|com}`)

    private static func exchangeViaDIOAuth2(
        ticket: String,
        clientID: String,
        grantType: String,
        region: GarminRegion
    ) async throws -> GarminCNSession {
        let url = URL(string: "https://\(region.diAuthHost)/di-oauth2-service/oauth/token")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        let basicCreds = Data("\(clientID):".utf8).base64EncodedString()
        request.setValue("Basic \(basicCreds)", forHTTPHeaderField: "Authorization")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("GCM-iOS-5.7.2", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 18

        let formItems: [(String, String)] = [
            ("client_id", clientID),
            ("service_ticket", ticket),
            ("grant_type", grantType),
            ("service_url", region.mobileIntegrationServiceURL),
        ]
        request.httpBody = formURLEncodedData(formItems)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = json["access_token"] as? String,
              !accessToken.isEmpty
        else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw GarminCNError.invalidResponse(status, String(body.prefix(140)))
        }

        let refreshToken = json["refresh_token"] as? String
        let expiresIn = (json["expires_in"] as? Double) ?? Double(json["expires_in"] as? Int ?? 3600)
        return GarminCNSession(
            region: region,
            authMethod: .diOAuth2,
            accessToken: accessToken,
            refreshToken: refreshToken,
            expiresAt: Date().addingTimeInterval(expiresIn),
            clientID: clientID
        )
    }

    private static func refreshDIOAuth2Token(
        refreshToken: String,
        clientID: String,
        region: GarminRegion
    ) async throws -> GarminCNSession {
        let url = URL(string: "https://\(region.diAuthHost)/di-oauth2-service/oauth/token")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        let basicCreds = Data("\(clientID):".utf8).base64EncodedString()
        request.setValue("Basic \(basicCreds)", forHTTPHeaderField: "Authorization")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("GCM-iOS-5.7.2", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 18

        request.httpBody = formURLEncodedData([
            ("grant_type", "refresh_token"),
            ("client_id", clientID),
            ("refresh_token", refreshToken),
        ])

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = json["access_token"] as? String,
              !accessToken.isEmpty
        else {
            throw GarminCNError.sessionExpired
        }

        let nextRefresh = (json["refresh_token"] as? String) ?? refreshToken
        let expiresIn = (json["expires_in"] as? Double) ?? Double(json["expires_in"] as? Int ?? 3600)
        return GarminCNSession(
            region: region,
            authMethod: .diOAuth2,
            accessToken: accessToken,
            refreshToken: nextRefresh,
            expiresAt: Date().addingTimeInterval(expiresIn),
            clientID: clientID
        )
    }

    // MARK: - OAuth 1.0a Preauthorized -> OAuth 2.0 Fallback (`connectapi.garmin.{cn|com}`)

    private static func fetchOAuth1ConsumerCredentials() async -> (key: String, secret: String)? {
        if let key = configuredOAuth1ConsumerKey, let secret = configuredOAuth1ConsumerSecret {
            return (key, secret)
        }
        guard let url = URL(string: "https://thegarth.s3.amazonaws.com/oauth_consumer.json") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 6
        if let (data, resp) = try? await URLSession.shared.data(for: req),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let key = json["consumer_key"] as? String,
           let secret = json["consumer_secret"] as? String,
           !key.isEmpty, !secret.isEmpty
        {
            return (key, secret)
        }
        return nil
    }

    private static func exchangeViaOAuth1Preauthorized(
        ticket: String,
        region: GarminRegion
    ) async throws -> GarminCNSession {
        guard let consumer = await fetchOAuth1ConsumerCredentials() else {
            throw GarminCNError.authenticationFailed(tr("未能获取 OAuth1 客户端配置", "Failed fetching OAuth1 client config"))
        }
        let baseURL = "https://\(region.connectAPIHost)/oauth-service/oauth/preauthorized"
        let queryParams: [(String, String)] = [
            ("accepts-mfa-tokens", "true"),
            ("login-url", "https://\(region.ssoHost)/sso/embed"),
            ("ticket", ticket),
        ]

        var components = URLComponents(string: baseURL)!
        components.queryItems = queryParams.map { URLQueryItem(name: $0.0, value: $0.1) }
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue("com.garmin.android.apps.connectmobile", forHTTPHeaderField: "User-Agent")
        request.setValue(
            makeOAuth1AuthorizationHeader(
                method: "GET",
                baseURL: baseURL,
                queryOrBodyParams: queryParams,
                consumerKey: consumer.key,
                consumerSecret: consumer.secret,
                token: nil,
                tokenSecret: nil
            ),
            forHTTPHeaderField: "Authorization"
        )
        request.timeoutInterval = 18

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let bodyText = String(data: data, encoding: .utf8) ?? ""
        guard (200..<300).contains(status) else {
            throw GarminCNError.invalidResponse(status, String(bodyText.prefix(120)))
        }

        let parsed = parseFormEncodedResponse(bodyText)
        guard let oauthToken = parsed["oauth_token"],
              let oauthSecret = parsed["oauth_token_secret"],
              !oauthToken.isEmpty
        else {
            throw GarminCNError.authenticationFailed(tr("OAuth1 响应缺少 oauth_token", "OAuth1 response missing oauth_token"))
        }

        return try await exchangeOAuth1ForOAuth2(
            oauth1Token: oauthToken,
            oauth1Secret: oauthSecret,
            consumerKey: consumer.key,
            consumerSecret: consumer.secret,
            region: region
        )
    }

    private static func exchangeOAuth1ForOAuth2(
        oauth1Token: String,
        oauth1Secret: String,
        consumerKey: String,
        consumerSecret: String,
        region: GarminRegion
    ) async throws -> GarminCNSession {
        let baseURL = "https://\(region.connectAPIHost)/oauth-service/oauth/exchange/user/2.0"
        var request = URLRequest(url: URL(string: baseURL)!)
        request.httpMethod = "POST"
        request.setValue("com.garmin.android.apps.connectmobile", forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue(
            makeOAuth1AuthorizationHeader(
                method: "POST",
                baseURL: baseURL,
                queryOrBodyParams: [],
                consumerKey: consumerKey,
                consumerSecret: consumerSecret,
                token: oauth1Token,
                tokenSecret: oauth1Secret
            ),
            forHTTPHeaderField: "Authorization"
        )
        request.timeoutInterval = 18

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = json["access_token"] as? String,
              !accessToken.isEmpty
        else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw GarminCNError.invalidResponse(status, String(body.prefix(120)))
        }

        let expiresIn = (json["expires_in"] as? Double) ?? Double(json["expires_in"] as? Int ?? 3600)
        return GarminCNSession(
            region: region,
            authMethod: .oauth1Preauthorized,
            accessToken: accessToken,
            refreshToken: json["refresh_token"] as? String,
            expiresAt: Date().addingTimeInterval(expiresIn),
            oauth1Token: oauth1Token,
            oauth1TokenSecret: oauth1Secret,
            consumerKey: consumerKey,
            consumerSecret: consumerSecret
        )
    }

    // MARK: - RFC 5849 OAuth 1.0a HMAC-SHA1 Signing (Testable Pure Function)

    nonisolated static func makeOAuth1AuthorizationHeader(
        method: String,
        baseURL: String,
        queryOrBodyParams: [(String, String)],
        consumerKey: String,
        consumerSecret: String,
        token: String?,
        tokenSecret: String?,
        nonce: String = UUID().uuidString.replacingOccurrences(of: "-", with: ""),
        timestamp: String = "\(Int(Date().timeIntervalSince1970))"
    ) -> String {
        var oauthParams: [(String, String)] = [
            ("oauth_consumer_key", consumerKey),
            ("oauth_nonce", nonce),
            ("oauth_signature_method", "HMAC-SHA1"),
            ("oauth_timestamp", timestamp),
            ("oauth_version", "1.0"),
        ]
        if let token, !token.isEmpty {
            oauthParams.append(("oauth_token", token))
        }

        var combinedParams: [(String, String)] = oauthParams
        combinedParams.append(contentsOf: queryOrBodyParams)

        let encodedParams: [(String, String)] = combinedParams.map { pair in
            (oauthPercentEncode(pair.0), oauthPercentEncode(pair.1))
        }
        let allParams: [(String, String)] = encodedParams.sorted { (lhs: (String, String), rhs: (String, String)) -> Bool in
            if lhs.0 == rhs.0 {
                return lhs.1 < rhs.1
            }
            return lhs.0 < rhs.0
        }

        let normalizedParts: [String] = allParams.map { "\($0.0)=\($0.1)" }
        let normalizedParams = normalizedParts.joined(separator: "&")
        let signatureBase = "\(method.uppercased())&\(oauthPercentEncode(baseURL))&\(oauthPercentEncode(normalizedParams))"

        let signingKey = "\(oauthPercentEncode(consumerSecret))&\(oauthPercentEncode(tokenSecret ?? ""))"
        let mac = HMAC<Insecure.SHA1>.authenticationCode(
            for: Data(signatureBase.utf8),
            using: SymmetricKey(data: Data(signingKey.utf8))
        )
        let signature = Data(mac).base64EncodedString()
        oauthParams.append(("oauth_signature", signature))

        let sortedHeaderParams: [(String, String)] = oauthParams.sorted { $0.0 < $1.0 }
        let headerParts: [String] = sortedHeaderParams.map { pair in
            "\(oauthPercentEncode(pair.0))=\"\(oauthPercentEncode(pair.1))\""
        }
        let headerFields = headerParts.joined(separator: ", ")

        return "OAuth \(headerFields)"
    }

    nonisolated static func oauthPercentEncode(_ string: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return string.addingPercentEncoding(withAllowedCharacters: allowed) ?? string
    }

    private static func formURLEncodedData(_ pairs: [(String, String)]) -> Data? {
        pairs
            .map { "\(oauthPercentEncode($0.0))=\(oauthPercentEncode($0.1))" }
            .joined(separator: "&")
            .data(using: .utf8)
    }

    private static func parseFormEncodedResponse(_ raw: String) -> [String: String] {
        var dict: [String: String] = [:]
        for pair in raw.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            if parts.count == 2 {
                let k = String(parts[0]).removingPercentEncoding ?? String(parts[0])
                let v = String(parts[1]).removingPercentEncoding ?? String(parts[1])
                dict[k] = v
            }
        }
        return dict
    }
}
