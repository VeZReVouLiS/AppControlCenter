import AppKit
import Combine

@MainActor
final class AppLibrary: ObservableObject {
    static let shared = AppLibrary()

    @Published private(set) var localApps: [AppItem] = []
    @Published private(set) var linkedApps: [String: [AppItem]] = [:]
    @Published var linkedFolders: [LinkedFolder] = [] {
        didSet { saveLinkedFolders() }
    }
    @Published private(set) var updates: [String: AvailableUpdate] = [:]
    @Published private(set) var storeIDs: [String: Int] = [:]
    @Published private(set) var updateStates: [String: UpdateState] = [:]
    @Published private(set) var isScanning = false
    @Published private(set) var isCheckingUpdates = false
    @Published private(set) var isUpdatingAll = false
    @Published private(set) var lastCheck: Date?
    @Published private(set) var tools = Tools.detect()
    @Published private(set) var masInstallState: UpdateState?

    private var lastScan = Date.distantPast
    private var checkAfterScan = false
    private var observers: [NSObjectProtocol] = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: "linkedFolders"),
           let folders = try? JSONDecoder().decode([LinkedFolder].self, from: data) {
            linkedFolders = folders
        }
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.rescan() }
            })
        }
    }

    var allApps: [AppItem] {
        localApps + linkedFolders.flatMap { linkedApps[$0.id] ?? [] }
    }

    var updateCount: Int { updates.count }

    // MARK: Scanning

    func rescan() {
        guard !isScanning else { return }
        isScanning = true
        lastScan = Date()
        let folders = linkedFolders
        Task.detached(priority: .userInitiated) {
            let local = AppScanner.scanLocal()
            var linked: [String: [AppItem]] = [:]
            for folder in folders where folder.isAvailable {
                linked[folder.id] = AppScanner.scan(roots: [folder.url], linkedFolderID: folder.id)
            }
            let linkedResult = linked
            await MainActor.run {
                self.localApps = local
                self.linkedApps = linkedResult
                self.isScanning = false
                self.pruneUpdates()
                if self.checkAfterScan {
                    self.checkAfterScan = false
                    self.checkForUpdates()
                }
            }
            IconCache.shared.preload(local + linkedResult.values.flatMap { $0 })
        }
    }

    func rescanIfStale() {
        if Date().timeIntervalSince(lastScan) > 5 { rescan() }
    }

    /// Drops updates that were applied elsewhere (version changed) or whose app is gone.
    private func pruneUpdates() {
        let byID = Dictionary(allApps.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        updates = updates.filter { id, update in
            guard let app = byID[id] else { return false }
            return app.displayVersion == update.installedVersion
        }
        updateDockBadge()
    }

    // MARK: Linked folders

    func addLinkedFolders() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = L("linked.add.prompt")
        panel.message = L("linked.add.message")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !linkedFolders.contains(where: { $0.path == url.path }) {
            linkedFolders.append(LinkedFolder(path: url.path))
        }
        rescan()
    }

    func removeLinkedFolder(_ folder: LinkedFolder) {
        linkedFolders.removeAll { $0.id == folder.id }
        linkedApps[folder.id] = nil
        pruneUpdates()
    }

    func moveLinkedFolders(from source: IndexSet, to destination: Int) {
        linkedFolders.move(fromOffsets: source, toOffset: destination)
    }

    private func saveLinkedFolders() {
        if let data = try? JSONEncoder().encode(linkedFolders) {
            UserDefaults.standard.set(data, forKey: "linkedFolders")
        }
    }

    // MARK: Launching

    func launch(_ app: AppItem) {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: app.url, configuration: cfg) { _, error in
            if let error {
                DispatchQueue.main.async { NSAlert(error: error).runModal() }
            }
        }
        if UserDefaults.standard.bool(forKey: "hideAfterLaunch") {
            NSApp.hide(nil)
        }
    }

    func revealInFinder(_ app: AppItem) {
        NSWorkspace.shared.activateFileViewerSelecting([app.url])
    }

    func showInAppStore(_ app: AppItem) {
        guard let id = storeIDs[app.id] ?? app.storeItemID,
              let url = URL(string: "macappstore://apps.apple.com/app/id\(id)") else { return }
        NSWorkspace.shared.open(url)
    }

    func canShowInAppStore(_ app: AppItem) -> Bool {
        storeIDs[app.id] != nil || app.storeItemID != nil
    }

    // MARK: Updates

    func checkForUpdates() {
        if isScanning { checkAfterScan = true; return }
        guard !isCheckingUpdates else { return }
        isCheckingUpdates = true
        SelfUpdater.shared.check()
        tools = Tools.detect()
        let apps = allApps
        let tools = self.tools
        Task {
            let result = await UpdateChecker.check(apps: apps, tools: tools)
            self.updates = result.updates
            self.storeIDs = result.storeIDs
            self.lastCheck = Date()
            self.isCheckingUpdates = false
            self.updateDockBadge()
        }
    }

    var isUpdatingAnything: Bool {
        isUpdatingAll || updateStates.values.contains { if case .running = $0 { return true } else { return false } }
    }

    func isUpdating(_ app: AppItem) -> Bool {
        if case .running = updateStates[app.id] { return true }
        return false
    }

    func update(_ app: AppItem) {
        // iPhone/iPad apps can only be updated by the App Store itself.
        if app.isWrappediOS, case .appStore = updates[app.id]?.source {
            Updater.openAppStoreUpdates()
            return
        }
        Task { await performUpdate(app) }
    }

    func updateAll() {
        guard !isUpdatingAll else { return }
        isUpdatingAll = true
        let targets = allApps.filter { updates[$0.id] != nil && !isUpdating($0) }
        var storeItems: [(AppItem, Int)] = []
        var others: [AppItem] = []
        var iosApps: [AppItem] = []
        for app in targets {
            if case .appStore = updates[app.id]?.source, app.isWrappediOS {
                iosApps.append(app)
            } else if case .appStore(let id) = updates[app.id]?.source, tools.mas != nil {
                storeItems.append((app, id))
            } else {
                others.append(app)
            }
        }
        Task {
            if !storeItems.isEmpty { await performStoreBatch(storeItems) }
            // iPhone/iPad apps can only be updated by the App Store itself: open it once.
            if !iosApps.isEmpty { Updater.openAppStoreUpdates() }
            for app in others { await performUpdate(app) }
            isUpdatingAll = false
        }
    }

    /// All App Store updates in one go, so the admin password is asked only once.
    private func performStoreBatch(_ items: [(AppItem, Int)]) async {
        for (app, _) in items { updateStates[app.id] = .running(L("progress.needsAdmin")) }
        do {
            let errors = try await Updater.updateFromAppStore(items, tools: tools) { _ in }
            for (app, _) in items {
                if let error = errors[app.id] {
                    updateStates[app.id] = .failed(error.localizedDescription)
                } else {
                    finishSuccess(app)
                }
            }
            rescan()
        } catch {
            Log.write("App Store batch failed: \(error.localizedDescription)")
            for (app, _) in items { updateStates[app.id] = .failed(error.localizedDescription) }
        }
    }

    private func finishSuccess(_ app: AppItem) {
        IconCache.shared.invalidate(app.url.path)
        updates[app.id] = nil
        updateStates[app.id] = .succeeded
        updateDockBadge()
        Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if updateStates[app.id] == .succeeded { updateStates[app.id] = nil }
        }
    }

    private func performUpdate(_ app: AppItem) async {
        guard let update = updates[app.id], !isUpdating(app) else { return }
        updateStates[app.id] = .running(L("progress.starting"))
        tools = Tools.detect()
        do {
            try await Updater.perform(app: app, update: update, tools: tools) { message in
                Task { @MainActor in
                    if case .running = self.updateStates[app.id] {
                        self.updateStates[app.id] = .running(message)
                    }
                }
            }
            finishSuccess(app)
            rescan()
        } catch {
            Log.write("update failed: \(app.name) \(app.url.path): \(error.localizedDescription)")
            updateStates[app.id] = .failed(error.localizedDescription)
        }
    }

    func clearState(_ app: AppItem) {
        updateStates[app.id] = nil
    }

    func installMas() {
        guard let brew = tools.brew else { return }
        masInstallState = .running(L("progress.installingMas"))
        Task {
            let r = await Shell.run(brew, ["install", "mas"])
            tools = Tools.detect()
            masInstallState = r.ok && tools.mas != nil ? .succeeded : .failed(r.tail)
        }
    }

    private func updateDockBadge() {
        let show = UserDefaults.standard.bool(forKey: "dockBadge")
        NSApp.dockTile.badgeLabel = show && !updates.isEmpty ? "\(updates.count)" : nil
    }

    func refreshDockBadge() { updateDockBadge() }
}
