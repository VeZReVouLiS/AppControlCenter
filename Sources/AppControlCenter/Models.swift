import Foundation

/// Localized string lookup. Follows the Mac's language (System Settings → Language & Region).
func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

func L(_ key: String, _ args: CVarArg...) -> String {
    String(format: NSLocalizedString(key, comment: ""), locale: Locale.current, arguments: args)
}

enum AppKind: String {
    case system     // ships with macOS
    case appStore   // installed from the Mac App Store (including iPhone/iPad apps)
    case other      // installed by the user from anywhere else
}

struct AppItem: Identifiable, Hashable {
    let id: String              // full path, unique
    let url: URL
    let name: String
    let bundleID: String?
    let shortVersion: String?   // CFBundleShortVersionString
    let buildVersion: String?   // CFBundleVersion
    let kind: AppKind
    let hasMASReceipt: Bool
    let isWrappediOS: Bool
    let storeItemID: Int?
    let sparkleFeed: URL?
    let sparkleEDKey: String?
    let dateAdded: Date?
    let linkedFolderID: String? // nil = one of the standard Applications folders

    var isFromAppStore: Bool { hasMASReceipt || isWrappediOS }
    var displayVersion: String { shortVersion ?? buildVersion ?? "–" }

    static func == (lhs: AppItem, rhs: AppItem) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct SparkleItem: Equatable {
    let version: String         // sparkle:version (compared to CFBundleVersion)
    let shortVersion: String?
    let url: URL
    let edSignature: String?
    let minimumSystemVersion: String?
    let channel: String?
    let os: String?

    var displayVersion: String { shortVersion ?? version }
}

enum UpdateSource: Equatable {
    case appStore(trackID: Int)
    case homebrew(token: String)
    case sparkle(SparkleItem)
}

struct AvailableUpdate: Equatable {
    let version: String
    let source: UpdateSource
    /// Installed version at the time of the check; if it changes, the update was applied elsewhere.
    let installedVersion: String
}

enum UpdateState: Equatable {
    case running(String)
    case failed(String)
    case succeeded
}

struct LinkedFolder: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var path: String

    var url: URL { URL(fileURLWithPath: path) }
    var isAvailable: Bool { FileManager.default.fileExists(atPath: path) }

    var displayName: String {
        let comps = url.pathComponents
        if comps.count == 3, comps[1] == "Volumes" { return comps[2] }
        return FileManager.default.displayName(atPath: path)
    }

    var volumeName: String? {
        let comps = url.pathComponents
        if comps.count > 3, comps[1] == "Volumes" { return comps[2] }
        return nil
    }
}

enum AppFilter: String, CaseIterable, Identifiable {
    case all, system, installed, linked, updates
    var id: String { rawValue }

    /// The tab the window opens on when it doesn't reopen on the last one used.
    static var starting: AppFilter {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: "useDefaultTab") else { return .all }
        return AppFilter(rawValue: defaults.string(forKey: "defaultTab") ?? "") ?? .all
    }

    func title(updateCount: Int) -> String {
        switch self {
        case .all: return L("filter.all")
        case .system: return L("filter.system")
        case .installed: return L("filter.installed")
        case .linked: return L("filter.linked")
        case .updates: return updateCount > 0 ? L("filter.updates.count", updateCount) : L("filter.updates")
        }
    }
}

enum SortOrder: String, CaseIterable, Identifiable {
    case nameAscending, nameDescending, recentlyAdded
    var id: String { rawValue }

    var title: String {
        switch self {
        case .nameAscending: return L("sort.az")
        case .nameDescending: return L("sort.za")
        case .recentlyAdded: return L("sort.recent")
        }
    }
}

struct Tools: Equatable {
    var brew: String?
    var mas: String?

    static func detect() -> Tools {
        func find(_ name: String) -> String? {
            for dir in ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"] {
                let p = "\(dir)/\(name)"
                if FileManager.default.isExecutableFile(atPath: p) { return p }
            }
            return nil
        }
        return Tools(brew: find("brew"), mas: find("mas"))
    }
}

enum Version {
    /// True when `a` is a newer version than `b` (numeric, component-wise).
    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = parts(a), pb = parts(b)
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private static func parts(_ s: String) -> [Int] {
        s.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0.prefix(18)) }
    }
}
