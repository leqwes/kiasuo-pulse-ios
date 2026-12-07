import CryptoKit
import Foundation
import UserNotifications

public enum KiasuoAuthConfig {
    /// Identical Mobile Safari User-Agent used in both WKWebView and URLSession.
    public static let mobileSafariUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    public static let diagnosticsKey = "kp_auth_diagnostics_v1"
    public static let lastGradeCheckKey = "kp_last_grade_check_at"
    public static let lastSessionNotifKey = "kp_last_session_expired_notif_at"
    public static let sessionExpiredNotifThrottle: TimeInterval = 3 * 3600
}

public enum KiasuoHTTPOutcome {
    case success(Data, HTTPURLResponse, finalDomain: String)
    case authFailure(status: Int, finalDomain: String, redirectedToGosuslugi: Bool)
    case serverError(status: Int, finalDomain: String)
    case networkError(code: Int, description: String)
}

public enum KiasuoGradeParser {
    public static func normalizeNumeric(_ s: String) -> Double? {
        let clean = s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        if let exact = Double(clean), (1.0...5.0).contains(exact) { return exact }
        if clean.hasPrefix("5") { return 5 }
        if clean.hasPrefix("4") { return 4 }
        if clean.hasPrefix("3") { return 3 }
        if clean.hasPrefix("2") { return 2 }
        return nil
    }

    public static func sha256Short(_ str: String) -> String {
        let digest = SHA256.hash(data: Data(str.utf8))
        return digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    public static func parseLessonMarks(_ dto: KiasuoLessonMarksResponseDTO) -> [GradeItem] {
        var result: [GradeItem] = []
        var seen: [String: Int] = [:]

        for lesson in dto.lessons ?? [] {
            let subj = (lesson.subject ?? "Предмет").trimmingCharacters(in: .whitespacesAndNewlines)
            let lid = lesson.id.map { String($0) } ?? ""
            for slot in lesson.slots ?? [] {
                guard let rawVal = slot.mark?.value?.trimmingCharacters(in: .whitespacesAndNewlines), !rawVal.isEmpty else {
                    continue
                }
                let weightStr = (slot.mark?.weight ?? "1.0").replacingOccurrences(of: ",", with: ".")
                let weight = Double(weightStr) ?? 1.0
                let dateVal = String((slot.lesson_date ?? "").prefix(10))
                let updatedAt = (slot.updated_at ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

                var parts: [String] = []
                if let t = slot.text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                    parts.append(t)
                } else if let st = slot.short_text?.trimmingCharacters(in: .whitespacesAndNewlines), !st.isEmpty {
                    parts.append(st)
                }
                if let r = slot.remark?.trimmingCharacters(in: .whitespacesAndNewlines), !r.isEmpty {
                    parts.append(r)
                }
                if abs(weight - 1.0) > 1e-6 {
                    parts.append(String(format: "вес %g", weight))
                }

                let baseKey = "kiasuo_lm|\(lid)|\(subj)|\(dateVal)|\(rawVal)|\(updatedAt.isEmpty ? (slot.short_text ?? "") : updatedAt)"
                let occ = seen[baseKey, default: 0]
                seen[baseKey] = occ + 1
                let uid = sha256Short("\(baseKey)#\(occ)")

                result.append(GradeItem(
                    uid: uid,
                    subject: subj,
                    value: rawVal,
                    numericValue: normalizeNumeric(rawVal),
                    weight: weight,
                    dateStr: dateVal,
                    comment: parts.joined(separator: " · "),
                    updatedAt: updatedAt,
                    isNew: false
                ))
            }
        }
        return result
    }
}

private final class PerRequestRedirectDelegate: NSObject, URLSessionTaskDelegate {
    private let lock = NSLock()
    private var _finalHost: String?
    private var _redirectedToGosuslugi: Bool = false
    private let onIntermediateResponse: (HTTPURLResponse) -> Void

    var finalHost: String? {
        lock.lock()
        defer { lock.unlock() }
        return _finalHost
    }

    var redirectedToGosuslugi: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _redirectedToGosuslugi
    }

    init(onIntermediateResponse: @escaping (HTTPURLResponse) -> Void) {
        self.onIntermediateResponse = onIntermediateResponse
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        onIntermediateResponse(response)
        let targetHost = (request.url?.host ?? "").lowercased()
        lock.lock()
        if !targetHost.isEmpty {
            _finalHost = targetHost
        }
        let isEsia = targetHost.contains("esia.gosuslugi.ru") || targetHost.contains("gosuslugi.ru")
        if isEsia {
            _redirectedToGosuslugi = true
        }
        lock.unlock()

        if isEsia {
            // Stop before downloading Gosuslugi HTML; caller inspects finalHost / redirectedToGosuslugi
            completionHandler(nil)
        } else {
            var nextReq = request
            nextReq.setValue(KiasuoAuthConfig.mobileSafariUserAgent, forHTTPHeaderField: "User-Agent")
            completionHandler(nextReq)
        }
    }
}

/// Shared URLSession + unified HTTPCookieStorage + Keychain cookie persistence client.
/// Used by both the main KiasuoPulse app and the KiasuoPulseWidgets / AppIntent extension.
public final class KiasuoSessionClient {
    public static let shared = KiasuoSessionClient()

    private let stateLock = NSLock()
    public let cookieStorage: HTTPCookieStorage
    public let session: URLSession
    private var cachedAuth: PersistedAuthSession

    /// Optional callback invoked on main app to mirror URLSession Set-Cookie updates into WKWebsiteDataStore.default().
    public var onCookiesMirrored: (([HTTPCookie]) -> Void)?

    private init() {
        if let gid = SharedAppGroup.groupIdentifier {
            self.cookieStorage = HTTPCookieStorage.sharedCookieStorage(forGroupContainerIdentifier: gid)
        } else {
            self.cookieStorage = HTTPCookieStorage.shared
        }
        self.cookieStorage.cookieAcceptPolicy = .always

        let cfg = URLSessionConfiguration.default
        cfg.httpCookieStorage = self.cookieStorage
        cfg.httpShouldSetCookies = true
        cfg.httpCookieAcceptPolicy = .always
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 30
        cfg.httpAdditionalHeaders = [
            "User-Agent": KiasuoAuthConfig.mobileSafariUserAgent
        ]
        self.session = URLSession(configuration: cfg)

        self.cachedAuth = KeychainStore.load()
        hydrateCookieStorageFromAuth(self.cachedAuth)
    }

    // MARK: - Auth & Cookie State

    public func reloadFromKeychain() -> PersistedAuthSession {
        let loaded = KeychainStore.load()
        stateLock.lock()
        cachedAuth = loaded
        stateLock.unlock()
        hydrateCookieStorageFromAuth(loaded)
        return loaded
    }

    public func currentSession() -> PersistedAuthSession {
        stateLock.lock()
        defer { stateLock.unlock() }
        return cachedAuth
    }

    public func hasAnyCredentials() -> Bool {
        let s = currentSession()
        if !cleanedToken(s.bearerToken).isEmpty { return true }
        if !s.refreshToken.isEmpty { return true }
        let hasKiasuoCookie = s.cookies.contains { Self.isRelevantAuthDomain($0.domain) }
        return hasKiasuoCookie
    }

    public func cleanedToken(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("bearer ") {
            return String(trimmed.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
    }

    public func jwtExpiryDate(for rawToken: String) -> Date? {
        let raw = cleanedToken(rawToken)
        let parts = raw.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var b64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem != 0 { b64 += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: b64),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let exp = json["exp"] as? TimeInterval else { return nil }
        return Date(timeIntervalSince1970: exp)
    }

    public func isBearerExpiredLocally() -> Bool {
        let token = cleanedToken(currentSession().bearerToken)
        if token.isEmpty { return true }
        if let exp = jwtExpiryDate(for: token) {
            return exp.timeIntervalSinceNow < 30
        }
        return false
    }

    public static func isRelevantAuthDomain(_ domain: String) -> Bool {
        let d = domain.lowercased()
        return d.contains("kiasuo.ru") || d.contains("gosuslugi.ru") || d.contains("esia")
    }

    public func updateFromWebHarvest(
        bearerToken: String?,
        refreshToken: String?,
        refreshEndpoint: String?,
        cookies: [HTTPCookie],
        storageTokens: [String: String],
        storageKeyNames: [String]
    ) {
        stateLock.lock()
        var s = cachedAuth
        if let bt = bearerToken {
            let clean = cleanedToken(bt)
            if !clean.isEmpty { s.bearerToken = clean }
        }
        if let rt = refreshToken, !rt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            s.refreshToken = rt.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let ep = refreshEndpoint, !ep.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            s.refreshEndpoint = ep.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for (k, v) in storageTokens where !k.isEmpty && !v.isEmpty {
            s.storageTokens[k] = v
        }
        let allStorageKeys = Set(s.discoveredStorageKeys).union(storageKeyNames)
        s.discoveredStorageKeys = Array(allStorageKeys).sorted()

        let relevantCookies = cookies.filter { Self.isRelevantAuthDomain($0.domain) }
        s = mergeCookies(relevantCookies, into: s)
        s.updatedAt = Date()
        cachedAuth = s
        stateLock.unlock()

        for c in relevantCookies {
            cookieStorage.setCookie(c)
        }
        KeychainStore.save(s)
        updateDiagnosticsKeysOnly(cookieNames: s.discoveredCookieNames, storageKeys: s.discoveredStorageKeys)
    }

    public func updateBearerToken(_ token: String) {
        let clean = cleanedToken(token)
        guard !clean.isEmpty else { return }
        stateLock.lock()
        var s = cachedAuth
        s.bearerToken = clean
        s.updatedAt = Date()
        cachedAuth = s
        stateLock.unlock()
        KeychainStore.save(s)
    }

    public func updateRefreshHint(refreshToken: String? = nil, refreshEndpoint: String? = nil) {
        stateLock.lock()
        var s = cachedAuth
        var changed = false
        if let rt = refreshToken?.trimmingCharacters(in: .whitespacesAndNewlines), !rt.isEmpty, s.refreshToken != rt {
            s.refreshToken = rt
            changed = true
        }
        if let ep = refreshEndpoint?.trimmingCharacters(in: .whitespacesAndNewlines), !ep.isEmpty, s.refreshEndpoint != ep {
            s.refreshEndpoint = ep
            changed = true
        }
        if changed {
            s.updatedAt = Date()
            cachedAuth = s
        }
        stateLock.unlock()
        if changed {
            KeychainStore.save(s)
        }
    }

    public func clearAllAuth() {
        stateLock.lock()
        cachedAuth = PersistedAuthSession()
        stateLock.unlock()
        KeychainStore.clear()
        if let existing = cookieStorage.cookies {
            for c in existing where Self.isRelevantAuthDomain(c.domain) {
                cookieStorage.deleteCookie(c)
            }
        }
        saveDiagnostics(AuthDiagnostics())
    }

    private func hydrateCookieStorageFromAuth(_ auth: PersistedAuthSession) {
        for sc in auth.cookies {
            if let httpCookie = sc.toHTTPCookie() {
                cookieStorage.setCookie(httpCookie)
            }
        }
    }

    private func mergeCookies(_ incoming: [HTTPCookie], into auth: PersistedAuthSession) -> PersistedAuthSession {
        var copy = auth
        var byKey: [String: StoredCookie] = [:]
        for existing in copy.cookies {
            let k = "\(existing.domain.lowercased())|\(existing.path)|\(existing.name)"
            byKey[k] = existing
        }
        for c in incoming {
            guard let sc = StoredCookie(cookie: c) else { continue }
            let k = "\(sc.domain.lowercased())|\(sc.path)|\(sc.name)"
            if let exp = sc.expiresDate, exp < Date() {
                byKey.removeValue(forKey: k)
            } else {
                byKey[k] = sc
            }
        }
        copy.cookies = Array(byKey.values)
        let names = Set(copy.cookies.map(\.name)).union(copy.discoveredCookieNames)
        copy.discoveredCookieNames = Array(names).sorted()
        return copy
    }

    /// Parses Set-Cookie from EVERY HTTP response and persists updated cookies to storage + Keychain.
    private func captureResponseCookiesAndTokens(_ http: HTTPURLResponse) {
        var stringHeaders: [String: String] = [:]
        for (k, v) in http.allHeaderFields {
            if let ks = k as? String, let vs = v as? String {
                stringHeaders[ks] = vs
            }
        }

        var parsedCookies: [HTTPCookie] = []
        if let url = http.url {
            parsedCookies = HTTPCookie.cookies(withResponseHeaderFields: stringHeaders, for: url)
        }

        // Also check rotated Authorization header from server
        var rotatedBearer: String? = nil
        for (k, v) in stringHeaders {
            if k.lowercased() == "authorization" {
                let c = cleanedToken(v)
                if c.split(separator: ".").count == 3 {
                    rotatedBearer = c
                }
            }
        }

        for c in parsedCookies {
            cookieStorage.setCookie(c)
        }

        // Also pull any updated relevant cookies already sitting in cookieStorage
        let storageRelevant = (cookieStorage.cookies ?? []).filter { Self.isRelevantAuthDomain($0.domain) }
        let combined = parsedCookies + storageRelevant

        guard !combined.isEmpty || rotatedBearer != nil else { return }

        stateLock.lock()
        var s = cachedAuth
        if let rb = rotatedBearer, !rb.isEmpty {
            s.bearerToken = rb
        }
        if !combined.isEmpty {
            s = mergeCookies(combined, into: s)
        }
        s.updatedAt = Date()
        cachedAuth = s
        stateLock.unlock()

        KeychainStore.save(s)
        updateDiagnosticsKeysOnly(cookieNames: s.discoveredCookieNames, storageKeys: s.discoveredStorageKeys)

        if !parsedCookies.isEmpty {
            onCookiesMirrored?(parsedCookies)
        }
    }

    // MARK: - Diagnostics Storage (Key Names Only — NEVER Values!)

    public func loadDiagnostics() -> AuthDiagnostics {
        let ud = SharedAppGroup.userDefaults
        var diag = AuthDiagnostics()
        if let data = ud.data(forKey: KiasuoAuthConfig.diagnosticsKey),
           let decoded = try? JSONDecoder().decode(AuthDiagnostics.self, from: data) {
            diag = decoded
        }
        let s = currentSession()
        if diag.cookieKeyNames.isEmpty && !s.discoveredCookieNames.isEmpty {
            diag.cookieKeyNames = s.discoveredCookieNames
        }
        if diag.storageKeyNames.isEmpty && !s.discoveredStorageKeys.isEmpty {
            diag.storageKeyNames = s.discoveredStorageKeys
        }
        return diag
    }

    public func saveDiagnostics(_ diag: AuthDiagnostics) {
        if let data = try? JSONEncoder().encode(diag) {
            SharedAppGroup.userDefaults.set(data, forKey: KiasuoAuthConfig.diagnosticsKey)
        }
    }

    public func recordDiagnostics(
        httpStatus: Int?,
        finalDomain: String,
        errorDescription: String
    ) {
        let s = currentSession()
        var diag = loadDiagnostics()
        diag.lastHttpStatus = httpStatus
        if !finalDomain.isEmpty {
            diag.lastFinalDomain = finalDomain
        }
        diag.lastErrorDescription = errorDescription
        diag.cookieKeyNames = s.discoveredCookieNames
        diag.storageKeyNames = s.discoveredStorageKeys
        diag.updatedAt = Date()
        saveDiagnostics(diag)
    }

    private func updateDiagnosticsKeysOnly(cookieNames: [String], storageKeys: [String]) {
        var diag = loadDiagnostics()
        diag.cookieKeyNames = cookieNames
        diag.storageKeyNames = storageKeys
        saveDiagnostics(diag)
    }

    // MARK: - HTTP Requests

    private func makeRequest(
        url: URL,
        method: String = "GET",
        includeBearer: Bool = true,
        extraHeaders: [String: String] = [:],
        body: Data? = nil
    ) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.httpShouldHandleCookies = true
        req.timeoutInterval = 20
        req.setValue(KiasuoAuthConfig.mobileSafariUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        req.setValue("https://pwa.kiasuo.ru", forHTTPHeaderField: "Origin")
        req.setValue("https://pwa.kiasuo.ru/", forHTTPHeaderField: "Referer")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")

        let s = currentSession()
        if includeBearer {
            let tok = cleanedToken(s.bearerToken)
            if !tok.isEmpty {
                req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            }
        }

        // Attach X-XSRF-TOKEN header if XSRF-TOKEN cookie exists (Laravel/Sanctum sliding session support)
        if let xsrf = cookieStorage.cookies(for: url)?.first(where: { $0.name.uppercased() == "XSRF-TOKEN" }) {
            let decoded = xsrf.value.removingPercentEncoding ?? xsrf.value
            if !decoded.isEmpty {
                req.setValue(decoded, forHTTPHeaderField: "X-XSRF-TOKEN")
            }
        }

        for (k, v) in extraHeaders {
            req.setValue(v, forHTTPHeaderField: k)
        }
        if let body {
            req.httpBody = body
        }
        return req
    }

    public func performRequest(
        url: URL,
        method: String = "GET",
        includeBearer: Bool = true,
        extraHeaders: [String: String] = [:],
        body: Data? = nil
    ) async -> KiasuoHTTPOutcome {
        let req = makeRequest(
            url: url,
            method: method,
            includeBearer: includeBearer,
            extraHeaders: extraHeaders,
            body: body
        )
        let redirectDelegate = PerRequestRedirectDelegate { [weak self] intermediateHTTP in
            self?.captureResponseCookiesAndTokens(intermediateHTTP)
        }

        do {
            let (data, resp) = try await session.data(for: req, delegate: redirectDelegate)
            guard let http = resp as? HTTPURLResponse else {
                let msg = "Некорректный HTTP-ответ"
                recordDiagnostics(httpStatus: nil, finalDomain: url.host ?? "", errorDescription: msg)
                return .networkError(code: -1, description: msg)
            }

            // Capture Set-Cookie & rotated Authorization on EVERY response
            captureResponseCookiesAndTokens(http)

            let locationHost: String? = {
                for (k, v) in http.allHeaderFields {
                    if let ks = k as? String, ks.lowercased() == "location",
                       let vs = v as? String, let locURL = URL(string: vs, relativeTo: http.url) {
                        return locURL.host
                    }
                }
                return nil
            }()

            let finalHost = redirectDelegate.finalHost ?? locationHost ?? http.url?.host ?? url.host ?? ""
            let isEsia = redirectDelegate.redirectedToGosuslugi
                || finalHost.lowercased().contains("esia.gosuslugi.ru")
                || finalHost.lowercased().contains("gosuslugi.ru")

            if isEsia {
                recordDiagnostics(
                    httpStatus: http.statusCode,
                    finalDomain: finalHost,
                    errorDescription: "Редирект на Госуслуги (\(finalHost))"
                )
                return .authFailure(status: http.statusCode, finalDomain: finalHost, redirectedToGosuslugi: true)
            }

            if http.statusCode == 401 || http.statusCode == 403 {
                recordDiagnostics(
                    httpStatus: http.statusCode,
                    finalDomain: finalHost,
                    errorDescription: "HTTP \(http.statusCode) (\(finalHost))"
                )
                return .authFailure(status: http.statusCode, finalDomain: finalHost, redirectedToGosuslugi: false)
            }

            if (500...504).contains(http.statusCode) {
                recordDiagnostics(
                    httpStatus: http.statusCode,
                    finalDomain: finalHost,
                    errorDescription: "Сервер КИАСУО недоступен (HTTP \(http.statusCode))"
                )
                return .serverError(status: http.statusCode, finalDomain: finalHost)
            }

            if (300...399).contains(http.statusCode) {
                recordDiagnostics(
                    httpStatus: http.statusCode,
                    finalDomain: finalHost,
                    errorDescription: "Редирект HTTP \(http.statusCode) -> \(finalHost)"
                )
                return .authFailure(status: http.statusCode, finalDomain: finalHost, redirectedToGosuslugi: isEsia)
            }

            // Detect unexpected HTML login page returned with HTTP 200 on an API endpoint
            let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            if contentType.contains("text/html") && url.path.contains("/api/") {
                let snippet = String(data: data.prefix(2048), encoding: .utf8)?.lowercased() ?? ""
                let htmlEsia = snippet.contains("esia.gosuslugi.ru") || snippet.contains("госуслуг")
                recordDiagnostics(
                    httpStatus: http.statusCode,
                    finalDomain: finalHost,
                    errorDescription: "API вернул HTML вместо JSON"
                )
                return .authFailure(status: http.statusCode, finalDomain: finalHost, redirectedToGosuslugi: htmlEsia)
            }

            if (200...299).contains(http.statusCode) {
                recordDiagnostics(httpStatus: http.statusCode, finalDomain: finalHost, errorDescription: "")
                return .success(data, http, finalDomain: finalHost)
            }

            recordDiagnostics(
                httpStatus: http.statusCode,
                finalDomain: finalHost,
                errorDescription: "HTTP \(http.statusCode)"
            )
            return .serverError(status: http.statusCode, finalDomain: finalHost)
        } catch let urlErr as URLError {
            let desc = "URLError \(urlErr.code.rawValue): \(urlErr.localizedDescription)"
            recordDiagnostics(httpStatus: nil, finalDomain: url.host ?? "", errorDescription: desc)
            return .networkError(code: urlErr.code.rawValue, description: desc)
        } catch {
            let desc = error.localizedDescription
            recordDiagnostics(httpStatus: nil, finalDomain: url.host ?? "", errorDescription: desc)
            return .networkError(code: -1, description: desc)
        }
    }

    // MARK: - Step (a): URLSession Refresh (works in Background & AppIntents)

    /// Attempts to refresh the KIASUO session via URLSession using refresh_token / refreshEndpoint
    /// or sliding cookies (`/diary/me`), without dropping the session on network/5xx errors.
    public func attemptTokenRefreshViaURLSession() async -> Bool {
        let s = currentSession()
        let oldToken = cleanedToken(s.bearerToken)

        // 1. If a refreshEndpoint or refreshToken was captured, attempt token refresh directly
        if !s.refreshEndpoint.isEmpty || !s.refreshToken.isEmpty {
            var candidateEndpoints: [String] = []
            if !s.refreshEndpoint.isEmpty {
                candidateEndpoints.append(s.refreshEndpoint)
            }
            if !s.refreshToken.isEmpty {
                for fallback in [
                    "https://diaryapi.kiasuo.ru/diary/api/refresh",
                    "https://diaryapi.kiasuo.ru/diary/refresh",
                    "https://diaryapi.kiasuo.ru/oauth/token"
                ] where !candidateEndpoints.contains(fallback) {
                    candidateEndpoints.append(fallback)
                }
            }

            for epStr in candidateEndpoints {
                guard let epURL = URL(string: epStr) else { continue }
                var bodyDict: [String: Any] = [:]
                if !s.refreshToken.isEmpty {
                    bodyDict["refresh_token"] = s.refreshToken
                    bodyDict["grant_type"] = "refresh_token"
                }
                let bodyData = bodyDict.isEmpty ? nil : (try? JSONSerialization.data(withJSONObject: bodyDict))
                let outcome = await performRequest(
                    url: epURL,
                    method: "POST",
                    includeBearer: !oldToken.isEmpty && !isBearerExpiredLocally(),
                    extraHeaders: ["Content-Type": "application/json"],
                    body: bodyData
                )
                if case .success(let data, _, _) = outcome {
                    if extractAndPersistTokensFromJSON(data, oldToken: oldToken) {
                        return true
                    }
                }
            }
        }

        // 2. Touch /diary/me with unified cookieStorage (renew sliding XSRF-TOKEN / session cookies)
        if let meURL = URL(string: "https://diaryapi.kiasuo.ru/diary/me") {
            let outcome = await performRequest(
                url: meURL,
                method: "GET",
                includeBearer: false
            )
            if case .success(let data, _, _) = outcome {
                if extractAndPersistTokensFromJSON(data, oldToken: oldToken) {
                    return true
                }
                let latestTok = cleanedToken(currentSession().bearerToken)
                if !latestTok.isEmpty && latestTok != oldToken {
                    return true
                }
            }
        }

        // 3. Probe whether refreshed cookies alone authenticate /diary/api/user
        if let userURL = URL(string: "https://diaryapi.kiasuo.ru/diary/api/user") {
            let cookieOnly = await performRequest(url: userURL, method: "GET", includeBearer: false)
            if case .success(let data, _, _) = cookieOnly,
               (try? JSONDecoder().decode(KiasuoUserResponseDTO.self, from: data)) != nil {
                // Cookie auth is alive; clear stale expired bearer so requests don't fail on expired JWT header
                if isBearerExpiredLocally() {
                    stateLock.lock()
                    cachedAuth.bearerToken = ""
                    cachedAuth.updatedAt = Date()
                    let copy = cachedAuth
                    stateLock.unlock()
                    KeychainStore.save(copy)
                }
                return true
            }
        }

        return false
    }

    private func extractAndPersistTokensFromJSON(_ data: Data, oldToken: String) -> Bool {
        guard !data.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: data) else { return false }

        var foundAccess: String?
        var foundRefresh: String?

        func walk(_ obj: Any) {
            if let dict = obj as? [String: Any] {
                for (k, v) in dict {
                    let lk = k.lowercased()
                    if let str = v as? String, !str.isEmpty {
                        if lk == "access_token" || lk == "accesstoken" || lk == "token" || lk == "jwt" {
                            let c = cleanedToken(str)
                            if c.split(separator: ".").count == 3 || c.count > 20 {
                                foundAccess = c
                            }
                        } else if lk == "refresh_token" || lk == "refreshtoken" {
                            foundRefresh = str
                        }
                    } else {
                        walk(v)
                    }
                }
            } else if let arr = obj as? [Any] {
                for el in arr { walk(el) }
            }
        }

        walk(json)

        if let rt = foundRefresh {
            updateRefreshHint(refreshToken: rt)
        }
        if let at = foundAccess, !at.isEmpty, at != oldToken {
            updateBearerToken(at)
            return true
        }
        return false
    }

    // MARK: - Throttled Session-Expired Notification (Max Once per 3 Hours)

    public func sendSessionExpiredNotificationIfAllowed() {
        let ud = SharedAppGroup.userDefaults
        let now = Date()
        if let last = ud.object(forKey: KiasuoAuthConfig.lastSessionNotifKey) as? Date,
           now.timeIntervalSince(last) < KiasuoAuthConfig.sessionExpiredNotifThrottle {
            return
        }
        ud.set(now, forKey: KiasuoAuthConfig.lastSessionNotifKey)

        let content = UNMutableNotificationContent()
        content.title = "КИАСУО · Сессия слетела"
        content.body = "Сессия слетела — нажми для входа"
        content.sound = .default
        content.userInfo = ["kiasuo_action": "relogin"]

        let req = UNNotificationRequest(
            identifier: "kiasuo_session_expired",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(req)
    }

    public func sendNewGradeNotification(subject: String, value: String, shortDate: String, comment: String) {
        let content = UNMutableNotificationContent()
        content.title = "Новая оценка: \(value) · \(subject)"
        let note = comment.isEmpty ? "" : " (\(comment))"
        content.body = "\(shortDate)\(note)"
        content.sound = .default

        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    // MARK: - Lightweight Background Grade Check (for AppIntent / Shortcuts)

    /// Performs a lightweight grades check via URLSession if `minIntervalSeconds` (default 15m)
    /// have passed since the last check. Sends local notification on new grades or genuine auth failure.
    @discardableResult
    public func performLightweightGradeCheck(minIntervalSeconds: TimeInterval = 15 * 60) async -> Bool {
        _ = reloadFromKeychain()
        guard hasAnyCredentials() else { return false }

        let ud = SharedAppGroup.userDefaults
        let now = Date()
        if let lastCheck = ud.object(forKey: KiasuoAuthConfig.lastGradeCheckKey) as? Date,
           now.timeIntervalSince(lastCheck) < minIntervalSeconds {
            return false
        }

        let studentId = ud.string(forKey: "kp_student_id") ?? ""
        let periodId = ud.string(forKey: "kp_period_id") ?? ""
        guard !studentId.isEmpty, !periodId.isEmpty,
              let url = URL(string: "https://diaryapi.kiasuo.ru/diary/api/lesson_marks/\(periodId)?id=\(studentId)") else {
            return false
        }

        var outcome = await performRequest(url: url, method: "GET")
        if case .authFailure(_, _, _) = outcome {
            let refreshed = await attemptTokenRefreshViaURLSession()
            if refreshed {
                outcome = await performRequest(url: url, method: "GET")
            }
        }

        switch outcome {
        case .success(let data, _, _):
            ud.set(now, forKey: KiasuoAuthConfig.lastGradeCheckKey)
            guard let dto = try? JSONDecoder().decode(KiasuoLessonMarksResponseDTO.self, from: data) else {
                return false
            }
            let parsed = KiasuoGradeParser.parseLessonMarks(dto)
            var existing: [GradeItem] = []
            if let cachedData = ud.data(forKey: "kp_cached_grades_v1"),
               let decoded = try? JSONDecoder().decode([GradeItem].self, from: cachedData) {
                existing = decoded
            }
            let hadExisting = !existing.isEmpty
            let existingByUid = Dictionary(uniqueKeysWithValues: existing.map { ($0.uid, $0) })
            var newlyDetected: [GradeItem] = []

            let merged: [GradeItem] = parsed.map { item in
                if let old = existingByUid[item.uid] {
                    var copy = item
                    copy.isNew = old.isNew
                    return copy
                } else {
                    var copy = item
                    copy.isNew = hadExisting
                    if hadExisting { newlyDetected.append(copy) }
                    return copy
                }
            }

            if let encoded = try? JSONEncoder().encode(merged) {
                ud.set(encoded, forKey: "kp_cached_grades_v1")
                ud.set(now, forKey: "kp_last_sync_at")
            }
            for g in newlyDetected.prefix(5) {
                sendNewGradeNotification(subject: g.subject, value: g.value, shortDate: g.shortDate, comment: g.comment)
            }
            return true

        case .authFailure(_, _, let redirectedToGosuslugi):
            // Update timestamp so we don't hammer the API on repeated Shortcuts taps
            ud.set(now, forKey: KiasuoAuthConfig.lastGradeCheckKey)
            if redirectedToGosuslugi {
                sendSessionExpiredNotificationIfAllowed()
            } else {
                // Background URLSession could not renew token; notify user (throttled max 1/3h) without wiping cookies
                sendSessionExpiredNotificationIfAllowed()
            }
            return false

        case .serverError, .networkError:
            // NEVER drop session or send expired alert on network error / 500-504
            return false
        }
    }
}
