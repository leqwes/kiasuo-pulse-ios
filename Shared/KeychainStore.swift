import Foundation
import Security

public struct StoredCookie: Codable, Hashable {
    public let name: String
    public let value: String
    public let domain: String
    public let path: String
    public let expiresDate: Date?
    public let isSecure: Bool
    public let isHTTPOnly: Bool

    public init?(cookie: HTTPCookie) {
        self.name = cookie.name
        self.value = cookie.value
        self.domain = cookie.domain
        self.path = cookie.path
        self.expiresDate = cookie.expiresDate
        self.isSecure = cookie.isSecure
        self.isHTTPOnly = cookie.isHTTPOnly
    }

    public func toHTTPCookie() -> HTTPCookie? {
        var props: [HTTPCookiePropertyKey: Any] = [
            .name: name,
            .value: value,
            .domain: domain,
            .path: path,
            .version: 0,
        ]
        if let exp = expiresDate {
            props[.expires] = exp
        }
        if isSecure {
            props[.secure] = "TRUE"
        }
        if isHTTPOnly {
            props[HTTPCookiePropertyKey("HttpOnly")] = "TRUE"
        }
        return HTTPCookie(properties: props)
    }
}

public struct PersistedAuthSession: Codable {
    public var bearerToken: String
    public var refreshToken: String
    public var refreshEndpoint: String
    public var cookies: [StoredCookie]
    public var storageTokens: [String: String]
    public var discoveredCookieNames: [String]
    public var discoveredStorageKeys: [String]
    public var updatedAt: Date

    public init(
        bearerToken: String = "",
        refreshToken: String = "",
        refreshEndpoint: String = "",
        cookies: [StoredCookie] = [],
        storageTokens: [String: String] = [:],
        discoveredCookieNames: [String] = [],
        discoveredStorageKeys: [String] = [],
        updatedAt: Date = Date()
    ) {
        self.bearerToken = bearerToken
        self.refreshToken = refreshToken
        self.refreshEndpoint = refreshEndpoint
        self.cookies = cookies
        self.storageTokens = storageTokens
        self.discoveredCookieNames = discoveredCookieNames
        self.discoveredStorageKeys = discoveredStorageKeys
        self.updatedAt = updatedAt
    }
}

public enum KeychainStore {
    private static let service = "ru.kiasuopulse.auth.v2"
    private static let account = "kiasuo_session"
    private static let sharedMirrorFile = "kiasuo_session_mirror.json"

    public static func save(_ session: PersistedAuthSession) {
        guard let data = try? JSONEncoder().encode(session) else { return }

        // 1. Primary secure storage in Keychain (accessible after first unlock for background fetch)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(addQuery as CFDictionary, nil)

        // 2. Protected mirror in shared App Group container so KiasuoPulseWidgets / AppIntent can read it even when sideloaded
        let mirrorURL = SharedAppGroup.sharedFileURL(sharedMirrorFile)
        try? data.write(to: mirrorURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    public static func load() -> PersistedAuthSession {
        // Prefer Keychain first, then shared App Group mirror (used by Widget / AppIntent extension process)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        if SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
           let data = out as? Data,
           let decoded = try? JSONDecoder().decode(PersistedAuthSession.self, from: data) {
            // If shared mirror is newer (e.g., refreshed inside AppIntent), prefer the newer one
            if let mirror = loadMirror(), mirror.updatedAt > decoded.updatedAt {
                return mirror
            }
            return decoded
        }
        if let mirror = loadMirror() {
            return mirror
        }
        return PersistedAuthSession()
    }

    public static func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        let mirrorURL = SharedAppGroup.sharedFileURL(sharedMirrorFile)
        try? FileManager.default.removeItem(at: mirrorURL)
    }

    private static func loadMirror() -> PersistedAuthSession? {
        let mirrorURL = SharedAppGroup.sharedFileURL(sharedMirrorFile)
        guard let data = try? Data(contentsOf: mirrorURL) else { return nil }
        return try? JSONDecoder().decode(PersistedAuthSession.self, from: data)
    }
}
