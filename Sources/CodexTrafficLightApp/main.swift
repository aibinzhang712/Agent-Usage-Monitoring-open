// Modified in this fork on 2026-10-29; see README.md for the customization summary.
import Cocoa
import CodexTrafficLightCore
import Darwin

// One instance per state location, including direct binary launches outside LaunchServices.
let lockURL = StateStore.defaultStateURL().appendingPathExtension("app.lock")
try FileManager.default.createDirectory(at: lockURL.deletingLastPathComponent(), withIntermediateDirectories: true)
let instanceLock = open(lockURL.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
guard instanceLock >= 0 else { exit(1) }
guard flock(instanceLock, LOCK_EX | LOCK_NB) == 0 else { close(instanceLock); exit(0) }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
close(instanceLock)
