import Foundation

/// Resolves the active App Group dynamically from the signed bundle's embedded.mobileprovision
/// (`com.apple.security.application-groups`), so AltStore / SideStore / iloader App Group
/// rewriting never breaks data sharing between `KiasuoPulse` and `KiasuoPulseWidgets`.
public enum SharedAppGroup {
    public static let defaultGroupId = "group.ru.kiasuopulse.app"

    public static let groupIdentifier: String? = {
        for candidate in candidateGroupIdentifiers() {
            if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: candidate) != nil {
                return candidate
            }
        }
        return nil
    }()

    public static var containerURL: URL? {
        guard let gid = groupIdentifier else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: gid)
    }

    public static let userDefaults: UserDefaults = {
        if let gid = groupIdentifier, let suite = UserDefaults(suiteName: gid) {
            return suite
        }
        return .standard
    }()

    public static func sharedFileURL(_ filename: String) -> URL {
        if let container = containerURL {
            let dir = container.appendingPathComponent("Library/Application Support/KiasuoPulse", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir.appendingPathComponent(filename)
        }
        let fallbackDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: fallbackDir, withIntermediateDirectories: true)
        return fallbackDir.appendingPathComponent(filename)
    }

    /// One-time migration from `UserDefaults.standard` to shared App Group `UserDefaults`
    /// so upgrading over an earlier install preserves all cached data.
    public static func migrateStandardDefaultsIfNeeded(keys: [String]) {
        guard groupIdentifier != nil, userDefaults !== UserDefaults.standard else { return }
        let flag = "kp_migrated_to_app_group_v1"
        guard !userDefaults.bool(forKey: flag) else { return }
        let std = UserDefaults.standard
        for key in keys {
            if userDefaults.object(forKey: key) == nil, let val = std.object(forKey: key) {
                userDefaults.set(val, forKey: key)
            }
        }
        userDefaults.set(true, forKey: flag)
    }

    /// Collect candidate App Group IDs in priority order:
    /// 1) Signed `embedded.mobileprovision` `Entitlements.com.apple.security.application-groups`
    /// 2) `Info.plist` keys written by sideloaders (`ALTAppGroups`, `AppGroups`, `KiasuoAppGroupIdentifier`)
    /// 3) Default `group.ru.kiasuopulse.app` and bundle-derived fallback.
    private static func candidateGroupIdentifiers() -> [String] {
        var result: [String] = []

        // 1. Read signed entitlements from embedded.mobileprovision (present in both .app and .appex)
        if let provGroups = readProvisioningAppGroups() {
            for g in provGroups where !g.isEmpty && !result.contains(g) {
                result.append(g)
            }
        }

        // 2. Check Info.plist keys (AltStore / SideStore often inject ALTAppGroups)
        if let info = Bundle.main.infoDictionary {
            if let alt = info["ALTAppGroups"] as? [String] {
                for g in alt where !g.isEmpty && !result.contains(g) { result.append(g) }
            }
            if let appGroups = info["AppGroups"] as? [String] {
                for g in appGroups where !g.isEmpty && !result.contains(g) { result.append(g) }
            }
            if let single = info["KiasuoAppGroupIdentifier"] as? String, !single.isEmpty, !result.contains(single) {
                result.append(single)
            }
        }

        // 3. Static default + derived from main bundle ID (strip .widgets suffix when running in extension)
        if !result.contains(defaultGroupId) {
            result.append(defaultGroupId)
        }
        if let bid = Bundle.main.bundleIdentifier {
            let baseBid = bid.hasSuffix(".widgets") ? String(bid.dropLast(".widgets".count)) : bid
            let derived = "group.\(baseBid)"
            if !result.contains(derived) {
                result.append(derived)
            }
        }
        return result
    }

    private static func readProvisioningAppGroups() -> [String]? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let raw = try? Data(contentsOf: url),
              let ascii = String(data: raw, encoding: .isoLatin1),
              let startRange = ascii.range(of: "<plist"),
              let endRange = ascii.range(of: "</plist>") else {
            return nil
        }
        let plistStr = String(ascii[startRange.lowerBound..<endRange.upperBound])
        guard let plistData = plistStr.data(using: .utf8),
              let obj = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let entitlements = obj["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String] else {
            return nil
        }
        return groups
    }
}
