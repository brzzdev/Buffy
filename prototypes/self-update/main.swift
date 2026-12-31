// PROTOTYPE, throw away. Updates itself, runs under a login agent, and rewrites one mouse button to prove its permission.
import AppKit
import ServiceManagement
import Sparkle

let agentPlist = "dev.brzz.SimpleScroll.prototype.agent.plist"
let checkNow = Notification.Name("dev.brzz.SimpleScroll.prototype.check")
let gestureButton: Int64 = 5
let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as! String
let isAgent = CommandLine.arguments.contains("--agent")

func log(_ message: String) {
    let url = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/SimpleScrollPrototype.log")
    if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
    let stamp = Date.now.formatted(.iso8601.time(includingFractionalSeconds: true))
    let line = "\(stamp) v\(version) \(isAgent ? "agent " : "opened") pid=\(getpid()) ppid=\(getppid()) \(message)\n"
    let handle = try! FileHandle(forWritingTo: url)
    handle.seekToEndOfFile()
    handle.write(Data(line.utf8))
}

nonisolated(unsafe) var tap: CFMachPort?

let onButton: CGEventTapCallBack = { _, kind, event, _ in
    if kind == .tapDisabledByTimeout || kind == .tapDisabledByUserInput {
        log("tap disabled")
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    guard event.getIntegerValueField(.mouseEventButtonNumber) == gestureButton else { return Unmanaged.passUnretained(event) }
    event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(CGMouseButton.center.rawValue))
    if kind == .otherMouseDown { log("rewrote button 6 to a Middle Click") }
    return Unmanaged.passUnretained(event)
}

@MainActor final class App: NSObject, NSApplicationDelegate, SPUUpdaterDelegate {
    private var updater: SPUUpdater!
    private var trust = ""

    func applicationDidFinishLaunching(_: Notification) {
        log("launched from \(Bundle.main.bundlePath)")
        guard isAgent else {
            Task { await handOver() }
            return
        }
        watchPermission()
        startUpdater()
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        log("reopened by the user")
        return false
    }

    func applicationWillTerminate(_: Notification) { log("quitting normally") }

    private func handOver() async {
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier!)
            .filter { $0.processIdentifier != getpid() }
        guard others.isEmpty else {
            log("already running as \(others.map(\.processIdentifier)), exiting")
            exit(0)
        }
        let agent = SMAppService.agent(plistName: agentPlist)
        log("agent status \(agent.status.rawValue) before registering")
        if agent.status == .enabled {
            do { try await agent.unregister() } catch { log("unregister failed: \(error)") }
        }
        do { try agent.register() } catch { log("register failed: \(error)") }
        log("agent status \(agent.status.rawValue) after registering, exiting")
        exit(0)
    }

    private func watchPermission() {
        checkPermission()
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated { self.checkPermission() }
        }
    }

    private func checkPermission() {
        let wholeMac = AXIsProcessTrustedWithOptions([
            kAXTrustedCheckOptionTargetBundleIdentifier: kAXTrustedCheckTargetAllApplications,
        ] as CFDictionary)
        if tap == nil { createTap() }
        let now = "trusted=\(AXIsProcessTrusted()) wholeMac=\(wholeMac) tap=\(tap != nil)"
        guard now != trust else { return }
        trust = now
        log(now)
    }

    private func createTap() {
        let mask: CGEventMask = 1 << CGEventType.otherMouseDown.rawValue | 1 << CGEventType.otherMouseUp.rawValue
        tap = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: onButton, userInfo: nil
        )
        guard let tap else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
    }

    private func startUpdater() {
        let driver = SPUStandardUserDriver(hostBundle: .main, delegate: nil)
        updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: self)
        do { try updater.start() } catch { log("updater failed to start: \(error)") }
        DistributedNotificationCenter.default().addObserver(forName: checkNow, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                log("checking for updates")
                self.updater.checkForUpdatesInBackground()
            }
        }
    }

    func updater(_: SPUUpdater, didFindValidUpdate item: SUAppcastItem) { log("found v\(item.versionString)") }

    func updater(_: SPUUpdater, didAbortWithError error: any Error) { log("updater stopped: \(error.localizedDescription)") }

    func updater(
        _: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
        immediateInstallationBlock install: @escaping () -> Void
    ) -> Bool {
        log("installing v\(item.versionString) now")
        install()
        return true
    }
}

let delegate = App()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
