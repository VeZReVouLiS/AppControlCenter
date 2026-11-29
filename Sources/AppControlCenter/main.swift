import AppKit

/// One-time copy of settings (linked folders, preferences) from the app's former name, Rafi.
private func migrateFromRafi() {
    let defaults = UserDefaults.standard
    guard !defaults.bool(forKey: "migratedFromRafi") else { return }
    defaults.set(true, forKey: "migratedFromRafi")
    guard let old = UserDefaults(suiteName: "io.github.vezrevoulis.rafi")?.persistentDomain(forName: "io.github.vezrevoulis.rafi") else { return }
    for (key, value) in old where !key.hasPrefix("NS") && defaults.object(forKey: key) == nil {
        defaults.set(value, forKey: key)
    }
}

MainActor.assumeIsolated {
    migrateFromRafi()
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}
