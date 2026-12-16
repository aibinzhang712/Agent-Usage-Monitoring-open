import Cocoa
import ServiceManagement

@MainActor
final class FakeLoginItem: LoginItemService {
    var status: SMAppService.Status = .notRegistered
    var fail = false
    var registrations = 0
    func register() throws {
        registrations += 1
        if fail { throw NSError(domain: "test", code: 1) }
        status = .enabled
    }
    func unregister() throws { status = .notRegistered }
}

@main
struct PanelSettingsChecks {
    @MainActor static func main() throws {
        let suite = "pulse-settings-test-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = PanelPreferences(defaults: defaults)
        precondition(preferences.displayMode == .menuBar && !preferences.trackCodexActivity)
        preferences.displayMode = .notch
        preferences.trackCodexActivity = true
        let reloaded = PanelPreferences(defaults: defaults)
        precondition(reloaded.displayMode == .notch && reloaded.trackCodexActivity)
        preferences.displayMode = .menuBar
        preferences.trackCodexActivity = false
        precondition(PanelPreferences(defaults: defaults).displayMode == .menuBar)
        precondition(!PanelPreferences(defaults: defaults).trackCodexActivity)
        precondition(preferences.appearance == .system)
        preferences.appearance = .dark
        precondition(PanelPreferences(defaults: defaults).appearance == .dark)
        preferences.appearance = .light
        precondition(PanelPreferences(defaults: defaults).appearance == .light)
        preferences.appearance = .system
        precondition(preferences.appearance.native == nil)
        let navigation = PanelNavigation()
        navigation.showingSettings = true
        precondition(navigation.escape() && !navigation.showingSettings)
        precondition(!navigation.escape())
        let fake = FakeLoginItem()
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = LaunchAtLoginModel(service: fake, legacyURL: missing, isPackaged: true)
        func wait() {
            let deadline = Date().addingTimeInterval(3)
            while model.updating && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
            precondition(!model.updating)
        }
        precondition(!model.enabled && model.message == "已关闭")
        model.setEnabled(true)
        model.setEnabled(true)
        wait()
        precondition(fake.registrations == 1 && model.enabled && model.error == nil)
        model.setEnabled(false)
        wait()
        precondition(!model.enabled)
        fake.status = .requiresApproval
        model.refresh()
        precondition(model.enabled && model.requiresApproval && model.message.contains("尚未生效"))
        model.setEnabled(false)
        wait()
        precondition(!model.requiresApproval && !model.enabled)
        fake.fail = true
        model.setEnabled(true)
        wait()
        precondition(!model.enabled && model.error != nil)
        fake.fail = false
        model.setEnabled(true)
        wait()
        precondition(model.enabled && model.error == nil)
        print("PASS appearance persistence/system inheritance, two-stage Escape, login enable/disable, approval, failure/retry, in-flight deduplication; no real login items changed")
    }
}
