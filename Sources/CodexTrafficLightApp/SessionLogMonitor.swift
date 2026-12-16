import Cocoa
import CoreServices
import CodexTrafficLightCore

@MainActor
final class SessionLogMonitor {
    private let reader = CodexSessionActivityReader()
    private let worker = DispatchQueue(label: "com.codex.pulse.session-reader", qos: .utility, autoreleaseFrequency: .workItem)
    private let onChange: @MainActor ([CodexSessionActivity]) -> Void
    private let forcePolling = ProcessInfo.processInfo.environment["CODEX_PULSE_FORCE_POLLING"] == "1"
    private var stream: FSEventStreamRef?
    private var fileWatchers: [String: DispatchSourceFileSystemObject] = [:]
    private var fallback: Timer?
    private var scheduled: DispatchWorkItem?
    private var inFlight = false
    private var needsDiscovery = true
    private var dirtyPaths: Set<String> = []
    private var stopped = true
    private var generation = 0

    init(onChange: @escaping @MainActor ([CodexSessionActivity]) -> Void) { self.onChange = onChange }

    func start() {
        guard stopped else { return }
        stopped = false
        needsDiscovery = true
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let roots = Array(Set(CodexSessionActivityReader.defaultDirectories.map { $0.deletingLastPathComponent().path }))
        let callback: FSEventStreamCallback = { _, context, count, paths, flags, _ in
            guard let context else { return }
            let monitor = Unmanaged<SessionLogMonitor>.fromOpaque(context).takeUnretainedValue()
            let paths = paths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
            MainActor.assumeIsolated {
                for index in 0..<count {
                    let path = String(cString: paths[index])
                    let relevant = CodexSessionActivityReader.defaultDirectories.contains { path == $0.path || path.hasPrefix($0.path + "/") }
                    let dropped = flags[index] & FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped | kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagRootChanged) != 0
                    if dropped { monitor.needsDiscovery = true }
                    guard relevant || dropped else { continue }
                    if flags[index] & FSEventStreamEventFlags(kFSEventStreamEventFlagItemIsDir | kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRemoved | kFSEventStreamEventFlagItemRenamed) != 0 {
                        monitor.needsDiscovery = true
                    } else { monitor.dirtyPaths.insert(path) }
                    monitor.schedule()
                }
            }
        }
        if !forcePolling {
            stream = FSEventStreamCreate(nil, callback, &context, roots as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.15,
                FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer))
        }
        if let stream {
            FSEventStreamSetDispatchQueue(stream, .main)
            if !FSEventStreamStart(stream) { FSEventStreamInvalidate(stream); FSEventStreamRelease(stream); self.stream = nil }
        }
        // Repair missed events, expiry, sleep/wake or a temporarily unavailable watcher.
        fallback = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.rescan() }
        }
        fallback?.tolerance = 0.1
        rescan()
    }

    func rescan() { needsDiscovery = true; schedule() }
    private func schedule() {
        guard !stopped, scheduled == nil, !inFlight else { return }
        let version = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == version else { return }
            self.refresh()
        }
        scheduled = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: work)
    }
    private func refresh() {
        scheduled = nil
        guard !stopped else { return }
        let paths: [URL]? = needsDiscovery ? nil : dirtyPaths.map { URL(fileURLWithPath: $0) }
        needsDiscovery = false; dirtyPaths.removeAll(); inFlight = true
        let reader = reader
        let version = generation
        worker.async { [weak self] in
            let activities = reader.refresh(changedPaths: paths)
            let targets = reader.watchTargets
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.stopped, self.generation == version else { return }
                self.inFlight = false
                self.updateFileWatchers(targets)
                self.onChange(activities)
                if self.needsDiscovery || !self.dirtyPaths.isEmpty { self.schedule() }
            }
        }
    }
    // Vnode notifications observe writes to a still-open Codex transcript. Recursive FSEvents
    // alone can be coalesced or delayed, so it is only a discovery aid, never the only fast path.
    private func updateFileWatchers(_ targets: [URL]) {
        guard !forcePolling else { return }
        let desired = Set(targets.map(\.path))
        for path in Array(fileWatchers.keys) where !desired.contains(path) {
            fileWatchers.removeValue(forKey: path)?.cancel()
        }
        for url in targets where fileWatchers[url.path] == nil {
            let fd = open(url.path, O_EVTONLY)
            guard fd >= 0 else { continue } // The 1-second check also covers descriptor exhaustion.
            let watcher = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
                eventMask: [.write, .extend, .rename, .delete, .revoke], queue: .main)
            let path = url.path
            watcher.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !self.stopped else { return }
                    let events = self.fileWatchers[path]?.data ?? []
                    if !events.intersection([.rename, .delete, .revoke]).isEmpty {
                        self.fileWatchers.removeValue(forKey: path)?.cancel()
                        self.needsDiscovery = true
                    } else { self.dirtyPaths.insert(path) }
                    self.schedule()
                }
            }
            watcher.setCancelHandler { close(fd) }
            fileWatchers[path] = watcher
            watcher.resume()
        }
    }

    func stop() {
        stopped = true
        generation += 1
        inFlight = false
        scheduled?.cancel(); scheduled = nil
        fallback?.invalidate(); fallback = nil
        for watcher in fileWatchers.values { watcher.cancel() }
        fileWatchers.removeAll()
        if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) }
        stream = nil
    }
}
