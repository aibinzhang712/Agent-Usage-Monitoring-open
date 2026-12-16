// Modified in this fork on 2026-10-29; see README.md for the customization summary.
import Cocoa
import Combine
import CodexTrafficLightCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, StatusBarControllerDelegate {
    private let store = StateStore()
    private let preferences = PanelPreferences()
    private lazy var statusBar = StatusBarController(preferences: preferences)
    private var activitySubscription: AnyCancellable?
    private lazy var sessions = SessionLogMonitor { [weak self] activities in
        guard let self, self.preferences.trackCodexActivity else { return }
        do { self.apply(try self.store.reconcileSessions(activities)) }
        catch { NSLog("用量助手: state reconciliation failed: %@", String(describing: error)) }
    }
    private var stateWatcher: DispatchSourceFileSystemObject?
    private var expirationTimer: Timer?
    private var wakeObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusBar.delegate = self
        // A user relaunch starts a fresh run after an earlier CLI quit request.
        do { apply(try store.pruneStaleTasks(resetQuit: true)) }
        catch { apply(store.read()) }
        watchStateDirectory()
        updateActivityMonitoring()
        activitySubscription = preferences.$trackCodexActivity.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.updateActivityMonitoring()
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.preferences.trackCodexActivity { self.sessions.rescan() }
                self.reloadState()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        statusBar.presentEntry()
        return true
    }

    private func updateActivityMonitoring() {
        if preferences.trackCodexActivity {
            sessions.start()
            do { apply(try store.pruneStaleTasks()) } catch { reloadState() }
        } else {
            sessions.stop()
            expirationTimer?.invalidate(); expirationTimer = nil
            statusBar.apply(state: .idle)
        }
    }

    private func watchStateDirectory() {
        let directory = store.stateURL.deletingLastPathComponent()
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        catch { NSLog("用量助手: cannot create state directory: %@", String(describing: error)); return }
        let fd = open(directory.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let watcher = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        watcher.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.stateWatcher?.data.contains(.delete) == true || self.stateWatcher?.data.contains(.rename) == true {
                    self.stateWatcher?.cancel(); self.stateWatcher = nil; self.watchStateDirectory()
                }
                self.reloadState()
            }
        }
        watcher.setCancelHandler { close(fd) }
        stateWatcher = watcher; watcher.resume()
    }

    private func reloadState() { apply(store.read()) }

    private func apply(_ snapshot: StateSnapshot) {
        if snapshot.aggregateState == .quit { terminate(); return }
        expirationTimer?.invalidate(); expirationTimer = nil
        guard preferences.trackCodexActivity else { statusBar.apply(state: .idle); return }
        statusBar.apply(state: snapshot.aggregateState)
        if let expiry = snapshot.tasks.values.map({ $0.updatedAt.addingTimeInterval(Defaults.expirationSeconds(for: $0.state)) }).min() {
            expirationTimer = Timer.scheduledTimer(withTimeInterval: max(0.1, expiry.timeIntervalSinceNow + 0.01), repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    do { self.apply(try self.store.pruneStaleTasks()) }
                    catch { self.reloadState() }
                }
            }
            expirationTimer?.tolerance = 0.2
        }
    }

    func statusBarDidRequestClear() {
        do { apply(try store.pruneStaleTasks()) }
        catch { NSLog("用量助手: cleanup failed: %@", String(describing: error)) }
        sessions.rescan()
    }
    func statusBarDidRequestQuit() { terminate() }
    private func terminate() { sessions.stop(); stateWatcher?.cancel(); stateWatcher = nil; NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) {
        sessions.stop(); stateWatcher?.cancel(); expirationTimer?.invalidate()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
    }
}
