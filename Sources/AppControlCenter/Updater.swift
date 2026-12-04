import AppKit
import CryptoKit

enum UpdateError: LocalizedError {
    case masMissing
    case brewMissing
    case commandFailed(String)
    case nothingChanged
    case notOfferedYet
    case missingSignature
    case badSignature
    case unsupportedArchive(String)
    case noAppInArchive
    case codeSignatureInvalid
    case developerMismatch
    case appStillRunning
    case installerOpened
    case iOSAppNeedsAppStore

    var errorDescription: String? {
        switch self {
        case .masMissing: return L("error.masMissing")
        case .brewMissing: return L("error.brewMissing")
        case .commandFailed(let msg): return msg.isEmpty ? L("error.commandFailed") : msg
        case .nothingChanged: return L("error.nothingChanged")
        case .notOfferedYet: return L("error.notOfferedYet")
        case .missingSignature: return L("error.missingSignature")
        case .badSignature: return L("error.badSignature")
        case .unsupportedArchive(let ext): return L("error.unsupportedArchive", ext)
        case .noAppInArchive: return L("error.noAppInArchive")
        case .codeSignatureInvalid: return L("error.codeSignatureInvalid")
        case .developerMismatch: return L("error.developerMismatch")
        case .appStillRunning: return L("error.appStillRunning")
        case .installerOpened: return L("error.installerOpened")
        case .iOSAppNeedsAppStore: return L("error.iOSAppNeedsAppStore")
        }
    }
}

enum Updater {
    typealias Progress = (String) -> Void

    static func perform(app: AppItem, update: AvailableUpdate, tools: Tools, progress: @escaping Progress) async throws {
        switch update.source {
        case .appStore(let trackID):
            if app.isWrappediOS {
                // mas cannot update iPhone/iPad apps; only the App Store can.
                await MainActor.run { openAppStoreUpdates() }
                throw UpdateError.iOSAppNeedsAppStore
            }
            let errors = try await updateFromAppStore([(app, trackID)], tools: tools, progress: progress)
            if let error = errors[app.id] { throw error }

        case .homebrew(let token):
            guard let brew = tools.brew else { throw UpdateError.brewMissing }
            progress(L("progress.homebrew"))
            let r = await Shell.run(brew, ["upgrade", "--cask", "--greedy", token])
            guard r.ok else { throw UpdateError.commandFailed(r.tail) }
            try verifyChanged(app)

        case .sparkle(let item):
            try await SparkleInstaller.install(app: app, item: item, progress: progress)
        }
    }

    /// Updates several App Store apps with a single administrator prompt
    /// (mas 2+ needs root to install updates). Returns the error per app, if any.
    static func updateFromAppStore(_ items: [(AppItem, Int)], tools: Tools,
                                   progress: @escaping Progress) async throws -> [String: Error] {
        guard let mas = tools.mas else { throw UpdateError.masMissing }
        progress(L("progress.needsAdmin"))
        let ids = items.map { String($0.1) }.joined(separator: " ")
        // mas finds installed apps through Spotlight; make sure each one is indexed first,
        // otherwise it reports "No installed apps with ADAM ID …".
        for (app, _) in items { _ = await Shell.run("/usr/bin/mdimport", [app.url.path]) }
        for _ in 0..<10 {
            var missing = false
            for (app, id) in items {
                let r = await Shell.run("/usr/bin/mdls", ["-raw", "-name", "kMDItemAppStoreAdamID", app.url.path])
                if r.out.trimmingCharacters(in: .whitespacesAndNewlines) != String(id) { missing = true }
            }
            if !missing { break }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        // Run as root but tell mas who the real user is: it drops back to that user for the
        // App Store session and keeps root only for the installer step (same as `sudo mas update`).
        // `launchctl asuser` runs it inside the user's GUI session so it can reach the App Store
        // agents; a watchdog stops it if it stalls (exit 142 = SIGALRM).
        let uid = getuid()
        let env = "SUDO_UID=\(uid) SUDO_GID=\(getgid()) SUDO_USER=\(Shell.quote(NSUserName())) HOME=\(Shell.quote(NSHomeDirectory())) MAS_NO_AUTO_INDEX=1"
        let r = await Shell.runAsAdmin("/usr/bin/pkill -x mas; /bin/launchctl asuser \(uid) /usr/bin/env \(env) /usr/bin/perl -e 'alarm 900; exec @ARGV' \(Shell.quote(mas)) update \(ids) 2>&1")
        if !r.ok {
            if r.combined.contains("-128") { throw UpdateError.commandFailed(L("error.cancelled")) }
            // mas failed or stalled: hand over to the App Store's own Updates page.
            await MainActor.run { openAppStoreUpdates() }
            throw UpdateError.commandFailed(L("error.masFallback") + "\n" + r.tail)
        }
        var errors: [String: Error] = [:]
        for (app, _) in items {
            do { try verifyChanged(app) } catch UpdateError.nothingChanged {
                // mas succeeded without installing anything: the App Store doesn't offer this version here yet.
                errors[app.id] = UpdateError.notOfferedYet
            } catch { errors[app.id] = error }
        }
        return errors
    }

    @MainActor
    static func openAppStoreUpdates() {
        if let url = URL(string: "macappstore://showUpdatesPage") { NSWorkspace.shared.open(url) }
    }

    private static func verifyChanged(_ app: AppItem) throws {
        guard let fresh = AppScanner.makeItem(url: app.url, linkedFolderID: app.linkedFolderID) else { return }
        if fresh.shortVersion == app.shortVersion && fresh.buildVersion == app.buildVersion {
            throw UpdateError.nothingChanged
        }
    }
}

/// Installs updates for apps that use the Sparkle framework, without opening the app.
/// Security: verifies the EdDSA signature published in the appcast (when the app ships a
/// public key), the code signature of the new bundle, and that it comes from the same developer.
enum SparkleInstaller {
    static func install(app: AppItem, item: SparkleItem, progress: @escaping Updater.Progress) async throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("AppControlCenter-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        // 1. Download
        progress(L("progress.downloading"))
        let (tmp, response) = try await URLSession.shared.download(from: item.url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw UpdateError.commandFailed("HTTP \(http.statusCode)")
        }
        var fileName = item.url.lastPathComponent
        if fileName.isEmpty || !fileName.contains(".") {
            fileName = response.suggestedFilename ?? "update.zip"
        }
        let archive = work.appendingPathComponent(fileName)
        try fm.moveItem(at: tmp, to: archive)

        // 2. EdDSA signature
        progress(L("progress.verifying"))
        if let key = app.sparkleEDKey {
            guard let sig = item.edSignature else { throw UpdateError.missingSignature }
            guard let keyData = Data(base64Encoded: key.trimmingCharacters(in: .whitespacesAndNewlines)),
                  let sigData = Data(base64Encoded: sig.trimmingCharacters(in: .whitespacesAndNewlines)),
                  let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData) else {
                throw UpdateError.badSignature
            }
            let data = try Data(contentsOf: archive, options: .mappedIfSafe)
            guard publicKey.isValidSignature(sigData, for: data) else { throw UpdateError.badSignature }
        }

        // 3. Extract
        progress(L("progress.extracting"))
        let extracted = work.appendingPathComponent("extracted")
        try fm.createDirectory(at: extracted, withIntermediateDirectories: true)
        let lower = fileName.lowercased()

        if lower.hasSuffix(".zip") {
            let r = await Shell.run("/usr/bin/ditto", ["-x", "-k", archive.path, extracted.path])
            guard r.ok else { throw UpdateError.commandFailed(r.tail) }
        } else if lower.hasSuffix(".dmg") {
            let mount = work.appendingPathComponent("mount")
            try fm.createDirectory(at: mount, withIntermediateDirectories: true)
            let r = await Shell.run("/usr/bin/hdiutil", ["attach", archive.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path])
            guard r.ok else { throw UpdateError.commandFailed(r.tail) }
            var copy: Shell.Result?
            if let found = findApp(in: mount, bundleID: app.bundleID) {
                copy = await Shell.run("/usr/bin/ditto", [found.path, extracted.appendingPathComponent(found.lastPathComponent).path])
            }
            _ = await Shell.run("/usr/bin/hdiutil", ["detach", mount.path, "-force"])
            guard let copy else { throw UpdateError.noAppInArchive }
            guard copy.ok else { throw UpdateError.commandFailed(copy.tail) }
        } else if lower.hasSuffix(".tar") || lower.hasSuffix(".tar.gz") || lower.hasSuffix(".tgz")
                    || lower.hasSuffix(".tar.bz2") || lower.hasSuffix(".tbz") || lower.hasSuffix(".tar.xz") {
            let r = await Shell.run("/usr/bin/tar", ["-xf", archive.path, "-C", extracted.path])
            guard r.ok else { throw UpdateError.commandFailed(r.tail) }
        } else if lower.hasSuffix(".pkg") || lower.hasSuffix(".mpkg") {
            // Installer packages need the system Installer; hand it over.
            let keep = fm.temporaryDirectory.appendingPathComponent(fileName)
            try? fm.removeItem(at: keep)
            try fm.copyItem(at: archive, to: keep)
            await MainActor.run { _ = NSWorkspace.shared.open(keep) }
            throw UpdateError.installerOpened
        } else {
            throw UpdateError.unsupportedArchive((fileName as NSString).pathExtension)
        }

        guard let newApp = findApp(in: extracted, bundleID: app.bundleID) else { throw UpdateError.noAppInArchive }

        // 4. Code signature + same developer
        progress(L("progress.verifying"))
        let oldTeam = await teamID(of: app.url)
        if oldTeam != nil {
            let verify = await Shell.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path])
            guard verify.ok else { throw UpdateError.codeSignatureInvalid }
            let newTeam = await teamID(of: newApp)
            guard newTeam == oldTeam else { throw UpdateError.developerMismatch }
        }

        // 5. Quit the app if it is running
        let wasRunning = try await quitIfRunning(app)

        // 6. Replace
        progress(L("progress.installing"))
        try await replace(app.url, with: newApp)

        if wasRunning {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = false
            _ = try? await NSWorkspace.shared.openApplication(at: app.url, configuration: cfg)
        }
    }

    private static func findApp(in dir: URL, bundleID: String?) -> URL? {
        var candidates: [URL] = []
        func walk(_ url: URL, depth: Int) {
            guard depth <= 3, let items = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) else { return }
            for item in items where item.lastPathComponent != "__MACOSX" {
                if item.pathExtension == "app" {
                    candidates.append(item)
                } else if (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
                          (try? item.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true {
                    walk(item, depth: depth + 1)
                }
            }
        }
        walk(dir, depth: 0)
        if let bid = bundleID,
           let match = candidates.first(where: { Bundle(url: $0)?.bundleIdentifier == bid }) {
            return match
        }
        return bundleID == nil && candidates.count == 1 ? candidates.first : nil
    }

    private static func teamID(of url: URL) async -> String? {
        let r = await Shell.run("/usr/bin/codesign", ["-dv", "--verbose=2", url.path])
        for line in r.combined.split(separator: "\n") where line.hasPrefix("TeamIdentifier=") {
            let value = String(line.dropFirst("TeamIdentifier=".count))
            return value == "not set" ? nil : value
        }
        return nil
    }

    @MainActor
    private static func runningInstances(_ app: AppItem) -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            $0.bundleURL?.resolvingSymlinksInPath().path == app.url.resolvingSymlinksInPath().path
        }
    }

    private static func quitIfRunning(_ app: AppItem) async throws -> Bool {
        let running = await runningInstances(app)
        guard !running.isEmpty else { return false }
        await MainActor.run { running.forEach { $0.terminate() } }
        for _ in 0..<40 {
            try await Task.sleep(nanoseconds: 250_000_000)
            if await runningInstances(app).isEmpty { return true }
        }
        throw UpdateError.appStillRunning
    }

    private static func replace(_ dest: URL, with newApp: URL) async throws {
        let fm = FileManager.default
        let staged = dest.deletingLastPathComponent().appendingPathComponent(".\(dest.lastPathComponent).acc-new")
        try? fm.removeItem(at: staged)

        let copy = await Shell.run("/usr/bin/ditto", [newApp.path, staged.path])
        if copy.ok {
            do {
                try fm.trashItem(at: dest, resultingItemURL: nil)
                try fm.moveItem(at: staged, to: dest)
                return
            } catch {
                if !fm.fileExists(atPath: dest.path), fm.fileExists(atPath: staged.path) {
                    try? fm.moveItem(at: staged, to: dest)
                    if fm.fileExists(atPath: dest.path) { return }
                }
                try? fm.removeItem(at: staged)
            }
        }

        // Folder not writable by this user (e.g. root-owned app): ask for the admin password.
        let cmd = "/bin/rm -rf \(Shell.quote(dest.path)) && /usr/bin/ditto \(Shell.quote(newApp.path)) \(Shell.quote(dest.path))"
        let r = await Shell.runAsAdmin(cmd)
        guard r.ok else { throw UpdateError.commandFailed(r.tail) }
    }
}
