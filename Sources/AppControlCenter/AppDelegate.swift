import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private let library = AppLibrary.shared
    private var hotKey: HotKey?
    private var updateTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [
            "globalHotkey": true,
            "hideAfterLaunch": true,
            "linkedAtEnd": true,
            "autoCheckUpdates": true,
            "dockBadge": true,
            "iconSize": 72.0,
            "windowStyle": WindowStyle.standard.rawValue,
            "rememberTab": false,
            "useDefaultTab": false,
        ])

        // Stay running in the background, so the shortcut and update checks keep working.
        ProcessInfo.processInfo.disableAutomaticTermination("Runs in the background")
        ProcessInfo.processInfo.disableSuddenTermination()
        Log.write("launched \(SelfUpdater.shared.currentVersion)")

        buildMenu()
        resetTabIfNeeded()
        makeWindow()
        library.rescan()
        applyHotkey()

        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.applyHotkey()
                self?.applyWindowStyle()
            }
        }

        if UserDefaults.standard.bool(forKey: "autoCheckUpdates") {
            library.checkForUpdates()
        }
        // Developer aid: `AppControlCenter --snapshot out.png` renders the window offscreen and prints a report.
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            let out = URL(fileURLWithPath: CommandLine.arguments[i + 1])
            library.checkForUpdates()
            Task { @MainActor in
                for _ in 0..<240 where library.isScanning || library.isCheckingUpdates {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                }
                // ACC_TEST_UPDATE=<path>: also install the update for that app (used to test updaters).
                if let path = ProcessInfo.processInfo.environment["ACC_TEST_UPDATE"],
                   let app = library.allApps.first(where: { $0.url.path == path }) {
                    library.update(app)
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    for _ in 0..<480 where library.isUpdating(app) {
                        try? await Task.sleep(nanoseconds: 250_000_000)
                    }
                    FileHandle.standardError.write(Data("TEST UPDATE \(app.name): \(String(describing: library.updateStates[app.id]))\n".utf8))
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                writeSnapshot(to: out)
                NSApp.terminate(nil)
            }
        }

        updateTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in
                if UserDefaults.standard.bool(forKey: "autoCheckUpdates") { self?.library.checkForUpdates() }
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        library.rescanIfStale()
    }

    /// Floating mode: clicking another app (or the desktop) puts the window away. The app is hidden
    /// rather than its window closed, because "quit when the last window closes" utilities would
    /// otherwise quit it.
    func applicationDidResignActive(_ notification: Notification) {
        if WindowStyle.current == .floating, window.isVisible {
            NSApp.hide(nil)
        }
    }

    func applicationDidHide(_ notification: Notification) { windowWentAway() }

    func windowWillClose(_ notification: Notification) { windowWentAway() }

    /// The next time the window opens it starts fresh: no leftover search, and the right tab.
    private func windowWentAway() {
        NotificationCenter.default.post(name: .clearSearch, object: nil)
        resetTabIfNeeded()
    }

    /// Unless "remember the last tab" is on, the window next opens on the starting tab. Done while it is going
    /// away, so it never flashes the old tab. Skipped during updates: the password prompt can put
    /// the window away, and you should come back to the progress you were watching.
    private func resetTabIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: "rememberTab"), !library.isUpdatingAnything else { return }
        UserDefaults.standard.set(AppFilter.starting.rawValue, forKey: "filter")
    }

    /// Logs who asked, to tell a quit sent by another program from the user's own or a crash.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        var source = "from the app itself"
        if let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == AEEventID(kAEQuitApplication) {
            let pid = event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value ?? 0
            let app = NSRunningApplication(processIdentifier: pid)
            source = "requested by \(app?.bundleIdentifier ?? app?.localizedName ?? "unknown process") (pid \(pid))"
        }
        Log.write("quit \(source)")
        Log.flush()
        return .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // MARK: Window

    private func makeWindow() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1120, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.title = "App Control Center"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 760, height: 480)
        window.delegate = self
        applyWindowStyle()
        window.contentView = NSHostingView(rootView: ContentView(library: library))
        window.center()
        window.setFrameAutosaveName("ACCMainWindow")
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private var appliedStyle: WindowStyle?

    /// Floating: stays above other windows, follows you to the current Space, no title-bar buttons
    /// (Esc or a click elsewhere closes it). Standard: an ordinary window closed with its X button.
    private func applyWindowStyle() {
        let style = WindowStyle.current
        guard style != appliedStyle else { return }
        appliedStyle = style
        let floating = style == .floating
        window.level = floating ? .floating : .normal
        window.collectionBehavior = floating ? [.moveToActiveSpace, .fullScreenAuxiliary] : []
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = floating
        }
    }

    private func writeSnapshot(to url: URL) {
        guard let view = window.contentView else { return }
        if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
        }
        var report = "local=\(library.localApps.count) linked=\(library.linkedApps.values.map(\.count).reduce(0, +))\n"
        report += "system=\(library.localApps.filter { $0.kind == .system }.count) "
        report += "appStore=\(library.localApps.filter { $0.kind == .appStore }.count) "
        report += "other=\(library.localApps.filter { $0.kind == .other }.count)\n"
        report += "tools brew=\(library.tools.brew ?? "-") mas=\(library.tools.mas ?? "-")\n"
        for app in library.allApps where library.updates[app.id] != nil {
            let u = library.updates[app.id]!
            report += "UPDATE \(app.name): \(app.displayVersion) -> \(u.version) via \(u.source)\n"
        }
        FileHandle.standardError.write(Data(report.utf8))
    }

    func showWindow() {
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        NotificationCenter.default.post(name: .focusSearch, object: nil)
    }

    private func toggleWindow() {
        if NSApp.isActive && window.isVisible && window.isKeyWindow {
            NSApp.hide(nil)
        } else {
            showWindow()
        }
    }

    // MARK: Hotkey (⌥⌘A)

    private func applyHotkey() {
        let enabled = UserDefaults.standard.bool(forKey: "globalHotkey")
        if enabled, hotKey == nil {
            hotKey = HotKey(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(cmdKey | optionKey)) { [weak self] in
                Task { @MainActor in self?.toggleWindow() }
            }
        } else if !enabled, hotKey != nil {
            hotKey = nil
        }
    }

    // MARK: Menu

    private func buildMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: L("menu.about"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L("menu.settings"), action: #selector(openSettings), keyEquivalent: ",").target = self
        appMenu.addItem(withTitle: L("updates.check"), action: #selector(checkUpdates), keyEquivalent: "r").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L("menu.hide"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: L("menu.hideOthers"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L("menu.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: L("menu.file"))
        fileMenu.addItem(withTitle: L("linked.add") + "…", action: #selector(addFolder), keyEquivalent: "o").target = self
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: L("menu.close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu
        main.addItem(fileItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: L("menu.edit"))
        editMenu.addItem(withTitle: L("menu.undo"), action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: L("menu.redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L("menu.cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L("menu.copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L("menu.paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L("menu.selectAll"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L("menu.find"), action: #selector(focusSearch), keyEquivalent: "f").target = self
        editItem.submenu = editMenu
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: L("menu.window"))
        windowMenu.addItem(withTitle: L("menu.minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: L("menu.zoom"), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = main
    }

    @objc private func openSettings() {
        showWindow()
        NotificationCenter.default.post(name: .openSettings, object: nil)
    }

    @objc private func checkUpdates() {
        library.rescan()
        library.checkForUpdates()
    }

    @objc private func addFolder() {
        library.addLinkedFolders()
    }

    @objc private func focusSearch() {
        showWindow()
    }
}

enum WindowStyle: String, CaseIterable {
    case floating, standard

    static var current: WindowStyle {
        WindowStyle(rawValue: UserDefaults.standard.string(forKey: "windowStyle") ?? "") ?? .standard
    }
}

/// System-wide keyboard shortcut via Carbon (needs no Accessibility permission).
final class HotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let action: () -> Void

    init(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue().action()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handlerRef)

        let id = EventHotKeyID(signature: OSType(0x4143_4343), id: 1) // 'ACCC'
        RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
