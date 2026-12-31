import SwiftUI
import ServiceManagement

final class SettingsUIState: ObservableObject {
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var loginError: String?
}

struct SettingsView: View {
    @ObservedObject var library: AppLibrary
    @ObservedObject private var selfUpdater = SelfUpdater.shared
    @Environment(\.dismiss) private var dismiss

    @AppStorage("globalHotkey") private var globalHotkey = true
    @AppStorage("hideAfterLaunch") private var hideAfterLaunch = true
    @AppStorage("linkedAtEnd") private var linkedAtEnd = true
    @AppStorage("autoCheckUpdates") private var autoCheckUpdates = true
    @AppStorage("dockBadge") private var dockBadge = true
    @AppStorage("iconSize") private var iconSize: Double = 72
    @AppStorage("windowStyle") private var windowStyle = WindowStyle.standard.rawValue
    @AppStorage("rememberTab") private var rememberTab = false
    @AppStorage("useDefaultTab") private var useDefaultTab = false
    @AppStorage("defaultTab") private var defaultTab: AppFilter = .all
    @StateObject private var state = SettingsUIState()

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section(L("settings.general")) {
                    Picker(L("settings.window"), selection: $windowStyle) {
                        Text(L("settings.window.floating")).tag(WindowStyle.floating.rawValue)
                        Text(L("settings.window.standard")).tag(WindowStyle.standard.rawValue)
                    }
                    .pickerStyle(.radioGroup)
                    Toggle(L("settings.rememberTab"), isOn: $rememberTab)
                    if !rememberTab {
                        Toggle(L("settings.useDefaultTab"), isOn: $useDefaultTab)
                        if useDefaultTab {
                            Picker(L("settings.defaultTab"), selection: $defaultTab) {
                                ForEach(AppFilter.allCases) { Text($0.title(updateCount: 0)).tag($0) }
                            }
                        }
                    }
                    Toggle(L("settings.hotkey"), isOn: $globalHotkey)
                    Toggle(L("settings.hideAfterLaunch"), isOn: $hideAfterLaunch)
                    Toggle(L("settings.launchAtLogin"), isOn: $state.launchAtLogin)
                        .onChange(of: state.launchAtLogin) { setLaunchAtLogin($0) }
                    if let loginError = state.loginError {
                        Text(loginError).font(.caption).foregroundStyle(.red)
                    }
                    HStack {
                        Text(L("settings.iconSize"))
                        Slider(value: $iconSize, in: 48...112, step: 8)
                    }
                }

                Section {
                    Toggle(L("settings.linkedAtEnd"), isOn: $linkedAtEnd)
                    if library.linkedFolders.isEmpty {
                        Text(L("linked.none")).foregroundStyle(.secondary)
                    } else {
                        List {
                            ForEach(library.linkedFolders) { folder in
                                HStack {
                                    Image(systemName: folder.isAvailable ? "folder" : "externaldrive.badge.xmark")
                                        .foregroundStyle(folder.isAvailable ? Color.secondary : Color.orange)
                                    VStack(alignment: .leading) {
                                        Text(folder.displayName)
                                        Text(folder.path).font(.caption).foregroundStyle(.secondary)
                                            .lineLimit(1).truncationMode(.middle)
                                    }
                                    Spacer()
                                    Button {
                                        library.removeLinkedFolder(folder)
                                    } label: {
                                        Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                                    }
                                    .buttonStyle(.plain)
                                    .help(L("linked.remove"))
                                }
                            }
                            .onMove { library.moveLinkedFolders(from: $0, to: $1) }
                        }
                        .frame(minHeight: 60, maxHeight: 160)
                    }
                    Button(L("linked.add")) { library.addLinkedFolders() }
                } header: {
                    Text(L("filter.linked"))
                } footer: {
                    Text(L("settings.linked.footer")).font(.caption).foregroundStyle(.secondary)
                }

                Section {
                    Toggle(L("settings.autoCheck"), isOn: $autoCheckUpdates)
                    Toggle(L("settings.dockBadge"), isOn: $dockBadge)
                        .onChange(of: dockBadge) { _ in library.refreshDockBadge() }
                    toolRow(name: "Homebrew", path: library.tools.brew, detail: L("settings.tools.brew"))
                    toolRow(name: "mas", path: library.tools.mas, detail: L("settings.tools.mas"))
                    if library.tools.mas == nil {
                        if library.tools.brew != nil {
                            HStack {
                                Button(L("settings.tools.installMas")) { library.installMas() }
                                    .disabled(isInstallingMas)
                                masStatus
                            }
                        } else {
                            Text(L("settings.tools.noBrew")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text(L("settings.updates"))
                } footer: {
                    Text(L("settings.updates.footer")).font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)

            HStack {
                Text("App Control Center \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                    .font(.caption).foregroundStyle(.secondary)
                if let release = selfUpdater.available {
                    Button(L("selfUpdate.installShort", release.version)) { selfUpdater.install() }
                        .controlSize(.small)
                } else {
                    Button(selfUpdater.isChecking ? L("updates.checking") : L("selfUpdate.check")) { selfUpdater.check() }
                        .controlSize(.small)
                        .disabled(selfUpdater.isChecking)
                }
                Spacer()
                Button(L("settings.done")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 560, height: 640)
    }

    private var isInstallingMas: Bool {
        if case .running = library.masInstallState { return true }
        return false
    }

    @ViewBuilder
    private var masStatus: some View {
        switch library.masInstallState {
        case .running(let msg):
            ProgressView().controlSize(.small)
            Text(msg).font(.caption).foregroundStyle(.secondary)
        case .failed(let msg):
            Text(msg).font(.caption).foregroundStyle(.red).lineLimit(2)
        case .succeeded:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case nil:
            EmptyView()
        }
    }

    private func toolRow(name: String, path: String?, detail: String) -> some View {
        HStack(alignment: .top) {
            Image(systemName: path != nil ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(path != nil ? Color.green : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(name + (path == nil ? " — " + L("settings.tools.notInstalled") : ""))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            state.loginError = nil
        } catch {
            state.loginError = error.localizedDescription
            state.launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
