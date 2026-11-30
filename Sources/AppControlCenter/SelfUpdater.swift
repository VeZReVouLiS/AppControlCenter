import AppKit

/// Checks GitHub Releases for a newer App Control Center and installs it in place.
@MainActor
final class SelfUpdater: ObservableObject {
    static let shared = SelfUpdater()

    struct Release: Equatable {
        let version: String
        let notesURL: URL
        let downloadURL: URL?
    }

    static let repo = "VeZReVouLiS/AppControlCenter"

    @Published private(set) var available: Release?
    @Published private(set) var state: UpdateState?
    @Published private(set) var isChecking = false

    /// The running version. ACC_FAKE_VERSION overrides it, to test the update flow.
    var currentVersion: String {
        ProcessInfo.processInfo.environment["ACC_FAKE_VERSION"]
            ?? Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    private var dismissedVersion: String? {
        get { UserDefaults.standard.string(forKey: "selfUpdateDismissed") }
        set { UserDefaults.standard.set(newValue, forKey: "selfUpdateDismissed") }
    }

    var showBanner: Bool {
        guard let available else { return false }
        return available.version != dismissedVersion || state != nil
    }

    // MARK: Check

    private struct APIRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
        }
        let tag_name: String
        let html_url: URL
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]
    }

    func check() {
        guard !isChecking else { return }
        isChecking = true
        Task {
            defer { isChecking = false }
            guard let url = URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest") else { return }
            var request = URLRequest(url: url, timeoutInterval: 20)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("AppControlCenter/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let release = try? JSONDecoder().decode(APIRelease.self, from: data),
                  !release.draft, !release.prerelease else { return }

            let version = release.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            guard Version.isNewer(version, than: currentVersion) else {
                available = nil
                return
            }
            let zip = release.assets.first { $0.name.hasPrefix("AppControlCenter") && $0.name.hasSuffix(".zip") }
            available = Release(version: version, notesURL: release.html_url, downloadURL: zip?.browser_download_url)
            // Developer aid: ACC_TEST_SELFUPDATE=1 installs right away (pair with ACC_FAKE_VERSION).
            if ProcessInfo.processInfo.environment["ACC_TEST_SELFUPDATE"] != nil { install() }
        }
    }

    func dismiss() {
        dismissedVersion = available?.version
        objectWillChange.send()
    }

    func openReleaseNotes() {
        if let url = available?.notesURL { NSWorkspace.shared.open(url) }
    }

    // MARK: Install

    func install() {
        guard let release = available, state == nil || isFailed else { return }
        guard let downloadURL = release.downloadURL else { openReleaseNotes(); return }
        Task {
            do {
                state = .running(L("progress.downloading"))
                let newApp = try await download(downloadURL)
                state = .running(L("progress.verifying"))
                try await verify(newApp)
                state = .running(L("progress.installing"))
                try relaunch(replacingWith: newApp)
            } catch {
                Log.write("self-update failed: \(error.localizedDescription)")
                state = .failed(error.localizedDescription)
            }
        }
    }

    private var isFailed: Bool {
        if case .failed = state { return true }
        return false
    }

    private func download(_ url: URL) async throws -> URL {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("AppControlCenter-update-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let (file, response) = try await URLSession.shared.download(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SelfUpdateError.downloadFailed }
        let zip = work.appendingPathComponent("update.zip")
        try FileManager.default.moveItem(at: file, to: zip)
        let unzip = await Shell.run("/usr/bin/ditto", ["-x", "-k", zip.path, work.appendingPathComponent("x").path])
        guard unzip.ok else { throw SelfUpdateError.downloadFailed }
        let contents = (try? FileManager.default.contentsOfDirectory(at: work.appendingPathComponent("x"), includingPropertiesForKeys: nil)) ?? []
        guard let app = contents.first(where: { $0.pathExtension == "app" }) else { throw SelfUpdateError.noApp }
        return app
    }

    /// The download must be this same app (bundle identifier), newer, and have an intact code signature.
    private func verify(_ app: URL) async throws {
        guard let bundle = Bundle(url: app),
              bundle.bundleIdentifier == Bundle.main.bundleIdentifier else { throw SelfUpdateError.wrongApp }
        let version = bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        guard Version.isNewer(version, than: currentVersion) else { throw SelfUpdateError.notNewer }
        let sig = await Shell.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        guard sig.ok else { throw UpdateError.codeSignatureInvalid }
        // Downloads made by the app itself are not quarantined, so Gatekeeper won't ask for
        // "Open Anyway" again; clear the flag anyway in case something added it.
        _ = await Shell.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", app.path])
    }

    /// Quits, swaps the app bundle (old copy goes to the Trash) and reopens it.
    private func relaunch(replacingWith newApp: URL) throws {
        let dest = Bundle.main.bundleURL
        guard FileManager.default.isWritableFile(atPath: dest.deletingLastPathComponent().path) else {
            throw SelfUpdateError.notWritable
        }
        let trash = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".Trash/App Control Center \(currentVersion) \(Int(Date().timeIntervalSince1970)).app")
        let script = """
        while /bin/kill -0 \(getpid()) 2>/dev/null; do /bin/sleep 0.2; done
        /bin/mv \(Shell.quote(dest.path)) \(Shell.quote(trash.path)) || exit 1
        /usr/bin/ditto \(Shell.quote(newApp.path)) \(Shell.quote(dest.path)) || /bin/mv \(Shell.quote(trash.path)) \(Shell.quote(dest.path))
        /usr/bin/open \(Shell.quote(dest.path))
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script]
        try process.run()
        Log.write("self-update: installing \(newApp.lastPathComponent), quitting to relaunch")
        // A normal quit can be held up (e.g. an open sheet), and the swap script waits for this
        // process to exit, so make sure it does.
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { exit(0) }
        for window in NSApp.windows {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
        }
        NSApp.terminate(nil)
    }
}

enum SelfUpdateError: LocalizedError {
    case downloadFailed, noApp, wrongApp, notNewer, notWritable

    var errorDescription: String? {
        switch self {
        case .downloadFailed: return L("selfUpdate.error.download")
        case .noApp: return L("error.noAppInArchive")
        case .wrongApp: return L("selfUpdate.error.wrongApp")
        case .notNewer: return L("selfUpdate.error.notNewer")
        case .notWritable: return L("selfUpdate.error.notWritable")
        }
    }
}
