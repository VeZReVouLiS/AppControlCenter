import SwiftUI

extension Notification.Name {
    static let focusSearch = Notification.Name("ACCFocusSearch")
    static let clearSearch = Notification.Name("ACCClearSearch")
    static let openSettings = Notification.Name("ACCOpenSettings")
}

final class ContentUIState: ObservableObject {
    @Published var search = "" { didSet { query = SearchQuery(search) } }
    private(set) var query = SearchQuery("")
    @Published var showSettings = false
    @Published var hoveredID: String?
}

struct GridSection: Identifiable {
    let id: String
    let title: String?
    let subtitle: String?
    let apps: [AppItem]
    let folder: LinkedFolder?
}

struct ContentView: View {
    @ObservedObject var library: AppLibrary
    @StateObject private var ui = ContentUIState()
    @ObservedObject private var selfUpdater = SelfUpdater.shared
    @FocusState private var searchFocused: Bool

    @AppStorage("filter") private var filter: AppFilter = .all
    @AppStorage("sort") private var sort: SortOrder = .nameAscending
    @AppStorage("iconSize") private var iconSize: Double = 72
    @AppStorage("linkedAtEnd") private var linkedAtEnd = true

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.5)
            if selfUpdater.showBanner {
                selfUpdateBar
            }
            if filter == .updates, library.updateCount > 0 {
                updatesBar
            }
            grid
        }
        .background(VisualEffectBackground().ignoresSafeArea())
        .sheet(isPresented: $ui.showSettings) {
            SettingsView(library: library)
        }
        .onReceive(NotificationCenter.default.publisher(for: .focusSearch)) { _ in
            DispatchQueue.main.async { searchFocused = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: .clearSearch)) { _ in
            ui.search = ""
        }
        .onReceive(NotificationCenter.default.publisher(for: .openSettings)) { _ in
            ui.showSettings = true
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { searchFocused = true }
        }
        .onExitCommand {
            if !ui.search.isEmpty { ui.search = "" } else { NSApp.hide(nil) }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                searchField
                Spacer(minLength: 0)
            }
            .overlay(alignment: .trailing) { actionButtons }

            HStack(spacing: 12) {
                Picker("", selection: $filter) {
                    ForEach(AppFilter.allCases) { f in
                        Text(f.title(updateCount: library.updateCount)).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                Menu {
                    Picker("", selection: $sort) {
                        ForEach(SortOrder.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: {
                    Label(sort.title, systemImage: "arrow.up.arrow.down")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 12)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L("search.placeholder"), text: $ui.search)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onSubmit {
                    if let first = sections.first?.apps.first { library.launch(first) }
                }
            if !ui.search.isEmpty {
                Button { ui.search = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(width: 340)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 9))
    }

    private var actionButtons: some View {
        HStack(spacing: 4) {
            if library.isCheckingUpdates {
                ProgressView().controlSize(.small).padding(.horizontal, 6)
                    .help(L("updates.checking"))
            } else {
                iconButton("arrow.clockwise", help: checkHelp) {
                    library.rescan()
                    library.checkForUpdates()
                }
            }
            iconButton("folder.badge.plus", help: L("linked.add")) { library.addLinkedFolders() }
            iconButton("gearshape", help: L("settings.title")) { ui.showSettings = true }
        }
    }

    private var checkHelp: String {
        guard let last = library.lastCheck else { return L("updates.check") }
        let rel = RelativeDateTimeFormatter().localizedString(for: last, relativeTo: Date())
        return L("updates.check") + " — " + L("updates.lastChecked", rel)
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).frame(width: 28, height: 24)
        }
        .buttonStyle(.borderless)
        .help(help)
    }

    private var selfUpdateBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles").foregroundStyle(Color.accentColor)
            switch selfUpdater.state {
            case .running(let message):
                ProgressView().controlSize(.small)
                Text(message).font(.callout)
                Spacer()
            case .failed(let message):
                Text(L("selfUpdate.failed")).font(.callout).foregroundStyle(.red)
                    .help(message)
                Spacer()
                Button(L("selfUpdate.notes")) { selfUpdater.openReleaseNotes() }
                Button(L("selfUpdate.retry")) { selfUpdater.install() }
            default:
                Text(L("selfUpdate.available", selfUpdater.available?.version ?? "")).font(.callout)
                Spacer()
                Button(L("selfUpdate.notes")) { selfUpdater.openReleaseNotes() }
                Button(L("selfUpdate.later")) { selfUpdater.dismiss() }
                Button(L("selfUpdate.install")) { selfUpdater.install() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.12))
    }

    private var updatesBar: some View {
        HStack {
            Image(systemName: "arrow.down.circle.fill").foregroundStyle(Color.accentColor)
            Text(L("updates.available.count", library.updateCount))
                .font(.callout)
            Spacer()
            Button(L("updates.updateAll")) { library.updateAll() }
                .disabled(library.isUpdatingAll)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.3))
    }

    // MARK: Grid

    private var grid: some View {
        let sections = self.sections
        return ScrollView {
            if sections.allSatisfy({ $0.apps.isEmpty && $0.folder == nil }) {
                emptyState.padding(.top, 80)
            } else {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(sections) { section in
                        sectionView(section, showHeader: sections.count > 1 || section.folder != nil)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
            }
        }
    }

    @ViewBuilder
    private func sectionView(_ section: GridSection, showHeader: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if showHeader, let title = section.title {
                SectionHeader(title: title, subtitle: section.subtitle, folder: section.folder, library: library)
            }
            if let folder = section.folder, !folder.isAvailable {
                Label(L("linked.offline"), systemImage: "externaldrive.badge.xmark")
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
            } else if section.apps.isEmpty, section.folder != nil {
                Text(ui.search.isEmpty ? L("linked.empty") : L("search.noResults"))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: iconSize + 44, maximum: iconSize + 60), spacing: 10)],
                          alignment: .leading, spacing: 18) {
                    ForEach(section.apps) { app in
                        AppCell(app: app, iconSize: iconSize, library: library, ui: ui)
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: filter == .updates ? "checkmark.circle" : "square.grid.3x3")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text(emptyMessage).foregroundStyle(.secondary)
            if filter == .linked && library.linkedFolders.isEmpty {
                Button(L("linked.add")) { library.addLinkedFolders() }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var emptyMessage: String {
        if !ui.search.isEmpty { return L("search.noResults") }
        switch filter {
        case .updates: return library.isCheckingUpdates ? L("updates.checking") : L("updates.none")
        case .linked: return L("linked.none")
        default: return library.isScanning ? L("scanning") : L("apps.none")
        }
    }

    // MARK: Data

    private func matches(_ app: AppItem) -> Bool {
        ui.query.match(name: app.name, bundleID: app.bundleID) != nil
    }

    /// In the chosen order, with apps that match the search as typed first.
    private func sorted(_ apps: [AppItem]) -> [AppItem] {
        guard !ui.query.isEmpty else { return inSortOrder(apps) }
        let asTyped = apps.filter { ui.query.match(name: $0.name, bundleID: $0.bundleID) == .asTyped }
        let ids = Set(asTyped.map(\.id))
        return inSortOrder(asTyped) + inSortOrder(apps.filter { !ids.contains($0.id) })
    }

    private func inSortOrder(_ apps: [AppItem]) -> [AppItem] {
        switch sort {
        case .nameAscending:
            return apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .nameDescending:
            return apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedDescending }
        case .recentlyAdded:
            return apps.sorted { ($0.dateAdded ?? .distantPast) > ($1.dateAdded ?? .distantPast) }
        }
    }

    private var linkedSections: [GridSection] {
        library.linkedFolders.map { folder in
            let apps = sorted((library.linkedApps[folder.id] ?? []).filter(matches))
            let subtitle = folder.volumeName.map { L("linked.onVolume", $0) } ?? folder.path
            return GridSection(id: folder.id, title: folder.displayName, subtitle: subtitle, apps: apps, folder: folder)
        }
        .filter { ui.search.isEmpty || !$0.apps.isEmpty }
    }

    private var sections: [GridSection] {
        let local = library.localApps.filter(matches)
        switch filter {
        case .all:
            if linkedAtEnd {
                return [GridSection(id: "local", title: L("section.applications"), subtitle: nil, apps: sorted(local), folder: nil)]
                    + linkedSections
            }
            let linked = library.linkedFolders.flatMap { library.linkedApps[$0.id] ?? [] }.filter(matches)
            return [GridSection(id: "all", title: nil, subtitle: nil, apps: sorted(local + linked), folder: nil)]
        case .system:
            return [GridSection(id: "system", title: nil, subtitle: nil, apps: sorted(local.filter { $0.kind == .system }), folder: nil)]
        case .installed:
            return [GridSection(id: "installed", title: nil, subtitle: nil, apps: sorted(local.filter { $0.kind != .system }), folder: nil)]
        case .linked:
            return linkedSections
        case .updates:
            let apps = library.allApps.filter { library.updates[$0.id] != nil || library.updateStates[$0.id] != nil }.filter(matches)
            return [GridSection(id: "updates", title: nil, subtitle: nil, apps: sorted(apps), folder: nil)]
        }
    }
}

struct SectionHeader: View {
    let title: String
    let subtitle: String?
    let folder: LinkedFolder?
    @ObservedObject var library: AppLibrary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if folder != nil {
                Image(systemName: folder?.volumeName != nil || folder?.url.pathComponents.count == 3 ? "externaldrive" : "folder")
                    .foregroundStyle(.secondary)
            }
            Text(title).font(.title3.weight(.semibold))
            if let subtitle {
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if let folder {
                Menu {
                    Button(L("menu.showInFinder")) { NSWorkspace.shared.open(folder.url) }
                        .disabled(!folder.isAvailable)
                    Divider()
                    Button(L("linked.remove"), role: .destructive) { library.removeLinkedFolder(folder) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        }
    }
}

struct AppCell: View {
    let app: AppItem
    let iconSize: Double
    @ObservedObject var library: AppLibrary
    @ObservedObject var ui: ContentUIState
    private var hovering: Bool { ui.hoveredID == app.id }

    private var update: AvailableUpdate? { library.updates[app.id] }
    private var state: UpdateState? { library.updateStates[app.id] }

    var body: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Image(nsImage: IconCache.shared.icon(for: app.url.path))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: iconSize, height: iconSize)
                    .opacity(isRunning ? 0.45 : 1)
                    .overlay {
                        if isRunning { ProgressView().controlSize(.small) }
                    }
                badge.offset(x: 4, y: -2)
            }
            Text(app.name)
                .font(.system(size: 12))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            statusLine
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.primary.opacity(hovering ? 0.08 : 0))
        )
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onHover { inside in
            if inside { ui.hoveredID = app.id } else if ui.hoveredID == app.id { ui.hoveredID = nil }
        }
        .onTapGesture { library.launch(app) }
        .help(tooltip)
        .contextMenu { menu }
    }

    private var isRunning: Bool {
        if case .running = state { return true }
        return false
    }

    @ViewBuilder
    private var badge: some View {
        switch state {
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .symbolRenderingMode(.multicolor)
                .font(.system(size: 18))
                .background(Circle().fill(.background).padding(2))
        case .succeeded:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.white, .green)
                .font(.system(size: 18))
        default:
            if update != nil && !isRunning {
                Button { library.update(app) } label: {
                    Image(systemName: app.isWrappediOS ? "arrow.up.forward.app.fill" : "arrow.down.circle.fill")
                        .foregroundStyle(.white, Color.accentColor)
                        .font(.system(size: 20))
                }
                .buttonStyle(.plain)
                .help(app.isWrappediOS ? L("updates.inAppStore", update?.version ?? "") : L("updates.updateTo", update?.version ?? ""))
            }
        }
    }

    @ViewBuilder
    private var statusLine: some View {
        switch state {
        case .running(let msg):
            Text(msg).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        case .failed:
            Text(L("updates.failed")).font(.caption2).foregroundStyle(.red).lineLimit(1)
        case .succeeded:
            Text(L("updates.done")).font(.caption2).foregroundStyle(.green).lineLimit(1)
        case nil:
            if let update {
                Text("\(app.displayVersion) → \(update.version)")
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    private var sourceName: String {
        if let update {
            switch update.source {
            case .appStore: return L("source.appStore")
            case .homebrew: return "Homebrew"
            case .sparkle: return L("source.developer")
            }
        }
        switch app.kind {
        case .system: return L("source.system")
        case .appStore: return L("source.appStore")
        case .other: return L("source.other")
        }
    }

    private var tooltip: String {
        var lines = [app.name, L("tooltip.version", app.displayVersion), sourceName]
        if let update { lines.append(L("updates.updateTo", update.version)) }
        if case .failed(let msg) = state { lines.append("⚠️ " + msg) }
        lines.append(app.url.path)
        return lines.joined(separator: "\n")
    }

    @ViewBuilder
    private var menu: some View {
        Button(L("menu.open")) { library.launch(app) }
        if let update, !isRunning {
            Button(app.isWrappediOS ? L("updates.inAppStore", update.version) : L("updates.updateTo", update.version)) { library.update(app) }
        }
        if case .failed(let msg) = state {
            Button(L("menu.showError")) {
                let alert = NSAlert()
                alert.messageText = L("updates.failedFor", app.name)
                alert.informativeText = msg
                alert.runModal()
            }
            Button(L("menu.dismissError")) { library.clearState(app) }
        }
        Divider()
        Button(L("menu.showInFinder")) { library.revealInFinder(app) }
        if library.canShowInAppStore(app) {
            Button(L("menu.showInAppStore")) { library.showInAppStore(app) }
        }
        Button(L("menu.copyPath")) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(app.url.path, forType: .string)
        }
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .fullScreenUI
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
