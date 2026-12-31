import AppKit

enum AppScanner {
    static var localRoots: [URL] {
        // Developer aid: ACC_SCAN_ROOTS=/dir1:/dir2 scans only these (e.g. for clean screenshots).
        if let custom = ProcessInfo.processInfo.environment["ACC_SCAN_ROOTS"] {
            return custom.split(separator: ":").map { URL(fileURLWithPath: String($0)) }
        }
        return [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
        ]
    }

    static func scanLocal() -> [AppItem] {
        scan(roots: localRoots, linkedFolderID: nil)
    }

    static func scan(roots: [URL], linkedFolderID: String?, maxDepth: Int = 3) -> [AppItem] {
        var urls: [URL] = []
        var seen = Set<String>()
        for root in roots {
            collect(dir: root, depth: 0, maxDepth: maxDepth, into: &urls, seen: &seen)
        }
        return urls.compactMap { makeItem(url: $0, linkedFolderID: linkedFolderID) }
    }

    private static func collect(dir: URL, depth: Int, maxDepth: Int, into urls: inout [URL], seen: inout Set<String>) {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
        ) else { return }

        for url in contents {
            let resolved = url.resolvingSymlinksInPath()
            if url.pathExtension.lowercased() == "app" {
                if seen.insert(resolved.path).inserted { urls.append(url) }
                continue
            }
            guard depth < maxDepth else { continue }
            let values = try? resolved.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if values?.isDirectory == true, values?.isPackage != true {
                collect(dir: url, depth: depth + 1, maxDepth: maxDepth, into: &urls, seen: &seen)
            }
        }
    }

    static func makeItem(url: URL, linkedFolderID: String?) -> AppItem? {
        let fm = FileManager.default
        var infoURL = url.appendingPathComponent("Contents/Info.plist")
        var isWrapped = false
        var storeID: Int?
        var wrappedShortVersion: String?

        if !fm.fileExists(atPath: infoURL.path) {
            // iPhone/iPad app running on Apple silicon: App.app/Wrapper/Inner.app
            let wrappedInfo = url.appendingPathComponent("WrappedBundle/Info.plist")
            guard fm.fileExists(atPath: wrappedInfo.path) else { return nil }
            infoURL = wrappedInfo
            isWrapped = true
            let metaURL = url.appendingPathComponent("Wrapper/iTunesMetadata.plist")
            if let meta = NSDictionary(contentsOf: metaURL) as? [String: Any] {
                storeID = (meta["itemId"] as? NSNumber)?.intValue
                wrappedShortVersion = meta["bundleShortVersionString"] as? String
            }
        }

        let info = (NSDictionary(contentsOf: infoURL) as? [String: Any]) ?? [:]
        let bundleID = info["CFBundleIdentifier"] as? String
        let shortVersion = wrappedShortVersion ?? (info["CFBundleShortVersionString"] as? String)
        let buildVersion = info["CFBundleVersion"] as? String
        let hasReceipt = fm.fileExists(atPath: url.appendingPathComponent("Contents/_MASReceipt/receipt").path)

        var name = fm.displayName(atPath: url.path)
        if name.lowercased().hasSuffix(".app") { name = String(name.dropLast(4)) }

        let kind: AppKind
        if url.path.hasPrefix("/System/") {
            kind = .system
        } else if hasReceipt || isWrapped {
            kind = .appStore
        } else if let bid = bundleID, bid.hasPrefix("com.apple."), !bid.hasPrefix("com.apple.dt.") {
            kind = .system // e.g. Safari, which lives in /Applications
        } else {
            kind = .other
        }

        var feed: URL?
        if let s = info["SUFeedURL"] as? String {
            feed = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let values = try? url.resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey])

        return AppItem(
            id: url.path,
            url: url,
            name: name,
            bundleID: bundleID,
            shortVersion: shortVersion,
            buildVersion: buildVersion,
            kind: kind,
            hasMASReceipt: hasReceipt,
            isWrappediOS: isWrapped,
            storeItemID: storeID,
            sparkleFeed: feed,
            sparkleEDKey: info["SUPublicEDKey"] as? String,
            dateAdded: values?.addedToDirectoryDate ?? values?.creationDate,
            linkedFolderID: linkedFolderID
        )
    }
}

final class IconCache {
    static let shared = IconCache()
    private let cache = NSCache<NSString, NSImage>()

    func icon(for path: String) -> NSImage {
        if let cached = cache.object(forKey: path as NSString) { return cached }
        let image = NSWorkspace.shared.icon(forFile: path)
        image.size = NSSize(width: 256, height: 256)
        cache.setObject(image, forKey: path as NSString)
        return image
    }

    func invalidate(_ path: String) {
        cache.removeObject(forKey: path as NSString)
    }

    func preload(_ apps: [AppItem]) {
        for app in apps { _ = icon(for: app.url.path) }
    }
}
