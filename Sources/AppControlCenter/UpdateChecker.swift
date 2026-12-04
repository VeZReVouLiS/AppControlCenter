import Foundation

struct UpdateCheckResult {
    var updates: [String: AvailableUpdate] = [:]
    /// App Store item ID per app path, for "Show in App Store".
    var storeIDs: [String: Int] = [:]
}

enum UpdateChecker {
    static func check(apps: [AppItem], tools: Tools) async -> UpdateCheckResult {
        var result = UpdateCheckResult()

        // 1. Mac App Store (and iPhone/iPad apps)
        let storeApps = apps.filter { $0.isFromAppStore }
        let store = await checkAppStore(storeApps, mas: tools.mas)
        result.updates.merge(store.updates) { a, _ in a }
        result.storeIDs = store.storeIDs

        var remaining = apps.filter { !$0.isFromAppStore && $0.kind != .system }

        // 2. Homebrew casks (preferred over Sparkle so brew stays in sync)
        if let brew = tools.brew {
            let (updates, managed) = await checkHomebrew(apps: remaining, brew: brew)
            result.updates.merge(updates) { a, _ in a }
            remaining.removeAll { managed.contains($0.id) }
        }

        // 3. Sparkle appcasts
        let sparkleApps = remaining.filter { $0.sparkleFeed != nil }
        let sparkle = await checkSparkle(sparkleApps)
        result.updates.merge(sparkle) { a, _ in a }

        return result
    }

    // MARK: App Store

    private struct LookupResponse: Decodable {
        struct Item: Decodable {
            let trackId: Int
            let bundleId: String?
            let version: String
        }
        let results: [Item]
    }

    private static var countryCode: String {
        (Locale.current.region?.identifier ?? "US").lowercased()
    }

    private static func lookup(query: String) async -> [LookupResponse.Item] {
        guard let url = URL(string: "https://itunes.apple.com/lookup?\(query)&country=\(countryCode)") else { return [] }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Mozilla/5.0 (Macintosh) AppControlCenter", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let decoded = try? JSONDecoder().decode(LookupResponse.self, from: data) else { return [] }
        return decoded.results
    }

    private static func checkAppStore(_ apps: [AppItem], mas: String?) async -> UpdateCheckResult {
        var result = UpdateCheckResult()
        // The public lookup API can list a version before the App Store offers it to this Mac
        // (staged rollouts), and then `mas update` has nothing to install. For apps mas knows
        // about, only report what `mas outdated` reports too.
        var masKnown: Set<Int> = []
        var masOutdated: [Int: String] = [:]
        if let mas {
            let env = ["MAS_NO_AUTO_INDEX": "1"]
            async let list = Shell.run(mas, ["list"], env: env)
            async let outdated = Shell.run(mas, ["outdated"], env: env)
            let (l, o) = await (list, outdated)
            if l.ok && o.ok {
                masKnown = adamIDs(in: l.out)
                masOutdated = outdatedVersions(in: o.out)
            }
        }

        // Mac apps: look up by bundle identifier
        let macApps = apps.filter { !$0.isWrappediOS && $0.bundleID != nil }
        for chunk in macApps.chunked(into: 40) {
            let ids = chunk.compactMap { $0.bundleID }
                .joined(separator: ",")
                .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let items = await lookup(query: "bundleId=\(ids)&entity=macSoftware")
            let byBundle = Dictionary(items.compactMap { i in i.bundleId.map { ($0, i) } }, uniquingKeysWith: { a, _ in a })
            for app in chunk {
                guard let bid = app.bundleID, let item = byBundle[bid] else { continue }
                result.storeIDs[app.id] = item.trackId
                if masKnown.contains(item.trackId) && masOutdated[item.trackId] == nil { continue }
                let version = masOutdated[item.trackId] ?? item.version
                if let installed = app.shortVersion, Version.isNewer(version, than: installed) {
                    result.updates[app.id] = AvailableUpdate(version: version, source: .appStore(trackID: item.trackId), installedVersion: installed)
                }
            }
        }

        // iPhone/iPad apps are skipped on purpose: only the App Store itself can update them,
        // so listing them here would just offer a button that cannot work.
        return result
    }

    /// The ADAM IDs at the start of each line of `mas list` / `mas outdated` output.
    private static func adamIDs(in output: String) -> Set<Int> {
        Set(output.split(separator: "\n").compactMap { line in
            line.split(separator: " ", omittingEmptySubsequences: true).first.flatMap { Int($0) }
        })
    }

    /// ADAM ID → offered version from `mas outdated` lines like "123  Name  (1.0 -> 1.1)".
    private static func outdatedVersions(in output: String) -> [Int: String] {
        var result: [Int: String] = [:]
        for line in output.split(separator: "\n") {
            guard let id = line.split(separator: " ").first.flatMap({ Int($0) }),
                  let arrow = line.range(of: "-> ") else { continue }
            let version = line[arrow.upperBound...].prefix { $0 != ")" }
            result[id] = String(version).trimmingCharacters(in: .whitespaces)
        }
        return result
    }

    // MARK: Homebrew

    private static func checkHomebrew(apps: [AppItem], brew: String) async -> ([String: AvailableUpdate], Set<String>) {
        let info = await Shell.run(brew, ["info", "--cask", "--json=v2", "--installed"])
        guard info.ok,
              let json = try? JSONSerialization.jsonObject(with: Data(info.out.utf8)) as? [String: Any],
              let casks = json["casks"] as? [[String: Any]] else { return ([:], []) }

        var tokenForApp: [String: String] = [:]
        for cask in casks {
            guard let token = cask["token"] as? String, let artifacts = cask["artifacts"] as? [Any] else { continue }
            for artifact in artifacts {
                guard let dict = artifact as? [String: Any], let appList = dict["app"] as? [Any] else { continue }
                for entry in appList {
                    if let name = entry as? String {
                        tokenForApp[(name as NSString).lastPathComponent] = token
                    } else if let d = entry as? [String: Any], let target = d["target"] as? String {
                        tokenForApp[(target as NSString).lastPathComponent] = token
                    }
                }
            }
        }

        // Casks install into /Applications or ~/Applications; copies elsewhere are not brew's.
        let caskDirs: Set<String> = ["/Applications", FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]
        let managedApps = apps.filter {
            tokenForApp[$0.url.lastPathComponent] != nil && caskDirs.contains($0.url.deletingLastPathComponent().path)
        }
        guard !managedApps.isEmpty else { return ([:], []) }

        var outdated: [String: String] = [:]
        let out = await Shell.run(brew, ["outdated", "--cask", "--greedy", "--json=v2"])
        if let json = try? JSONSerialization.jsonObject(with: Data(out.out.utf8)) as? [String: Any],
           let list = json["casks"] as? [[String: Any]] {
            for c in list {
                guard let name = c["name"] as? String, let version = c["current_version"] as? String else { continue }
                outdated[name] = version.split(separator: ",").first.map(String.init) ?? version
            }
        }

        var updates: [String: AvailableUpdate] = [:]
        for app in managedApps {
            guard let token = tokenForApp[app.url.lastPathComponent], let version = outdated[token] else { continue }
            updates[app.id] = AvailableUpdate(version: version, source: .homebrew(token: token), installedVersion: app.displayVersion)
        }
        return (updates, Set(managedApps.map(\.id)))
    }

    // MARK: Sparkle

    private static func checkSparkle(_ apps: [AppItem]) async -> [String: AvailableUpdate] {
        var updates: [String: AvailableUpdate] = [:]
        for chunk in apps.chunked(into: 8) {
            await withTaskGroup(of: (String, AvailableUpdate?).self) { group in
                for app in chunk {
                    group.addTask { (app.id, await checkSparkle(app)) }
                }
                for await (id, update) in group {
                    if let update { updates[id] = update }
                }
            }
        }
        return updates
    }

    private static func checkSparkle(_ app: AppItem) async -> AvailableUpdate? {
        guard let feed = app.sparkleFeed, feed.scheme?.hasPrefix("http") == true else { return nil }
        var request = URLRequest(url: feed, timeoutInterval: 20)
        request.setValue("AppControlCenter/1.0 Sparkle/2", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }

        let items = AppcastParser.parse(data)
        guard let best = bestItem(items) else { return nil }

        let installed = app.buildVersion ?? app.shortVersion ?? "0"
        guard Version.isNewer(best.version, than: installed) else { return nil }
        // Guard against feeds whose sparkle:version is actually the marketing version.
        if let short = best.shortVersion, let appShort = app.shortVersion, short == appShort { return nil }
        return AvailableUpdate(version: best.displayVersion, source: .sparkle(best), installedVersion: app.displayVersion)
    }

    static func bestItem(_ items: [SparkleItem]) -> SparkleItem? {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let current = "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        return items
            .filter { $0.channel == nil }
            .filter { $0.os == nil || $0.os == "macos" }
            .filter { item in
                guard let min = item.minimumSystemVersion else { return true }
                return !Version.isNewer(min, than: current)
            }
            .max { Version.isNewer($1.version, than: $0.version) }
    }
}

final class AppcastParser: NSObject, XMLParserDelegate {
    private var items: [SparkleItem] = []
    private var current: [String: String]?
    private var enclosure: [String: String]?
    private var deltaDepth = 0
    private var text = ""

    static func parse(_ data: Data) -> [SparkleItem] {
        let delegate = AppcastParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.items
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String] = [:]) {
        text = ""
        if name == "item" {
            current = [:]
            enclosure = nil
        } else if name == "sparkle:deltas" {
            deltaDepth += 1
        } else if name == "enclosure", current != nil, deltaDepth == 0, enclosure == nil {
            enclosure = attributes
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) {
        if name == "sparkle:deltas" {
            deltaDepth = max(0, deltaDepth - 1)
        } else if name == "item" {
            defer { current = nil; enclosure = nil }
            guard let item = current, let enc = enclosure,
                  let urlString = enc["url"], let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
                  let version = enc["sparkle:version"] ?? item["sparkle:version"] else { return }
            items.append(SparkleItem(
                version: version,
                shortVersion: enc["sparkle:shortVersionString"] ?? item["sparkle:shortVersionString"],
                url: url,
                edSignature: enc["sparkle:edSignature"],
                minimumSystemVersion: item["sparkle:minimumSystemVersion"],
                channel: item["sparkle:channel"],
                os: enc["sparkle:os"]
            ))
        } else if current != nil, deltaDepth == 0 {
            current?[name] = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        text = ""
    }
}

extension Array {
    func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
