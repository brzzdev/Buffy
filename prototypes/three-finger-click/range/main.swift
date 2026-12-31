// PROTOTYPE, throw away. Launches one twin at a time and records what its clicks look like to an app.
import AppKit
import Synchronization

let clicksPerRound = 20
let middleAppID = "com.knollsoft.Middle"

enum Kind: String, CaseIterable { case blood, off, swift }

enum Round: String, CaseIterable {
    case threeFinger = "Three-finger clicks"
    case ordinary = "One-finger clicks"
    case swipes = "Three-finger swipes"

    var instruction: String {
        switch self {
        case .threeFinger: "Press the trackpad with three fingers \(clicksPerRound) times inside this box."
        case .ordinary: "Press with one finger \(clicksPerRound) times inside this box."
        case .swipes: "Swipe with three fingers \(clicksPerRound) times, any direction, without pressing. Then press Return."
        }
    }
}

func uptimeNs() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }

func percentile(_ values: [Double], _ p: Double) -> Double {
    guard !values.isEmpty else { return .nan }
    let sorted = values.sorted()
    return sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))]
}

func ms(_ value: Double) -> String { value.isNaN ? "–" : String(format: "%.2f", value) }

@MainActor final class Log {
    let url: URL
    private let handle: FileHandle

    init() {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/BuffyPrototype")
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appending(path: "session-\(Int(Date.now.timeIntervalSince1970)).log")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try! FileHandle(forWritingTo: url)
    }

    func write(_ line: String) {
        handle.write(Data("\(Date.now.ISO8601Format()) \(line)\n".utf8))
    }
}

@MainActor final class TwinRunner {
    let log: Log
    private(set) var kind = Kind.off
    private(set) var state = "off"
    private(set) var crashes = 0
    private(set) var tapDisables = 0
    private(set) var middles = 0
    private(set) var presses = 0
    var onChange: () -> Void = {}
    private var arguments: [String] = []
    private var process: Process?

    init(log: Log) {
        self.log = log
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard let kb = self.footprintKB else { return }
                self.log.write("memory twin=\(self.kind.rawValue) footprint_kb=\(kb)")
            }
        }
    }

    var footprintKB: UInt64? {
        guard let process, process.isRunning else { return nil }
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(process.processIdentifier, RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? info.ri_phys_footprint / 1024 : nil
    }

    func run(_ next: Kind, arguments: [String] = []) {
        stop()
        kind = next
        self.arguments = arguments
        presses = 0
        middles = 0
        log.write("select twin=\(next.rawValue)")
        launch()
    }

    func stop() {
        let old = process
        process = nil
        old?.terminate()
        old?.waitUntilExit()
        state = "off"
    }

    private func launch() {
        guard kind != .off else { onChange(); return }
        let child = Process()
        child.executableURL = Bundle.main.executableURL!.deletingLastPathComponent().appending(path: "twin-\(kind.rawValue)")
        child.arguments = arguments
        let pipe = Pipe()
        child.standardError = pipe
        child.standardOutput = pipe
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            let text = String(decoding: data, as: UTF8.self)
            DispatchQueue.main.async { MainActor.assumeIsolated { text.split(separator: "\n").forEach { self.received(String($0)) } } }
        }
        child.terminationHandler = { ended in
            DispatchQueue.main.async { MainActor.assumeIsolated { self.ended(ended) } }
        }
        state = "starting"
        process = child
        try! child.run()
        onChange()
    }

    private func received(_ line: String) {
        log.write("twin=\(kind.rawValue) \(line)")
        if line == "ready" { state = "ready" }
        if line == "refused" { state = "refused" }
        if line.hasPrefix("tap-disabled") { tapDisables += 1 }
        if line.hasPrefix("press ") {
            presses += 1
            if line.contains("middle=true") { middles += 1 }
        }
        onChange()
    }

    private func ended(_ child: Process) {
        guard child === process else { return }
        log.write("ended twin=\(kind.rawValue) status=\(child.terminationStatus) signal=\(child.terminationReason == .uncaughtSignal)")
        process = nil
        guard state != "refused" else { onChange(); return }
        crashes += 1
        state = "restarting"
        onChange()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { if self.state == "restarting" { self.launch() } } }
    }
}

struct Arrival { let button: Int; let delayMs: Double; let tag: Int64 }

final class Pad: NSView {
    var text = "" { didSet { needsDisplay = true } }
    var onArrival: (Arrival) -> Void = { _ in }
    var onDrag: () -> Void = {}
    private var flash = NSColor.quaternarySystemFill { didSet { needsDisplay = true } }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { arrived(event, .systemBlue) }
    override func mouseDragged(with event: NSEvent) { onDrag() }
    override func otherMouseDown(with event: NSEvent) { arrived(event, .systemGreen) }
    override func rightMouseDown(with event: NSEvent) { arrived(event, .systemOrange) }

    private func arrived(_ event: NSEvent, _ colour: NSColor) {
        let delay = (ProcessInfo.processInfo.systemUptime - event.timestamp) * 1000
        flash = colour.withAlphaComponent(0.35)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { self.flash = .quaternarySystemFill }
        onArrival(Arrival(button: event.buttonNumber, delayMs: delay, tag: event.cgEvent?.getIntegerValueField(.eventSourceUserData) ?? 0))
    }

    override func draw(_ dirtyRect: NSRect) {
        flash.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        (text as NSString).draw(in: bounds.insetBy(dx: 24, dy: bounds.height / 2 - 30), withAttributes: [
            .font: NSFont.systemFont(ofSize: 17, weight: .medium), .foregroundColor: NSColor.labelColor, .paragraphStyle: style,
        ])
    }
}

@MainActor final class Range: NSObject, NSApplicationDelegate {
    let log = Log()
    lazy var runner = TwinRunner(log: log)
    let blind = Bool.random() ? [Kind.off, .blood, .swift] : [Kind.off, .swift, .blood]
    var revealed = false
    var round: Round?
    var arrivals: [Arrival] = []
    var drags = 0
    var pressesAtStart = 0
    var middlesAtStart = 0
    var rows: [String] = []

    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 640), styleMask: [.closable, .miniaturizable, .resizable, .titled], backing: .buffered, defer: false)
    let pad = Pad()
    let results = NSTextField(wrappingLabelWithString: "")
    let status = NSTextField(wrappingLabelWithString: "")
    lazy var trackpads = NSSegmentedControl(labels: ["Built-in", "Magic Trackpad"], trackingMode: .selectOne, target: nil, action: nil)
    lazy var twins = NSSegmentedControl(labels: ["Off", "X", "Y"], trackingMode: .selectOne, target: self, action: #selector(twinChosen))

    func applicationDidFinishLaunching(_ notification: Notification) {
        runner.onChange = { [weak self] in self?.refresh() }
        pad.onArrival = { [weak self] in self?.record($0) }
        pad.onDrag = { [weak self] in self?.drags += 1 }
        buildWindow()
        if let bench = Bench(arguments: CommandLine.arguments, range: self) { bench.start(); return }
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in MainActor.assumeIsolated { self.refresh() } }
        refresh()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { runner.stop() }

    func buildWindow() {
        trackpads.selectedSegment = 0
        twins.selectedSegment = 0
        let rounds = Round.allCases.enumerated().map { index, round in
            let button = NSButton(title: round.rawValue, target: self, action: #selector(roundChosen))
            button.tag = index
            return button
        }
        let finish = NSButton(title: "Finish round", target: self, action: #selector(finishRound))
        finish.keyEquivalent = "\r"
        let reveal = NSButton(title: "Reveal X and Y", target: self, action: #selector(reveal))
        results.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        results.isSelectable = true
        let stack = NSStackView(views: [
            NSStackView(views: [trackpads, twins, reveal]),
            NSStackView(views: rounds + [finish]),
            status, pad, results,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        window.contentView = stack
        window.title = "Buffy Prototype"
        pad.heightAnchor.constraint(equalToConstant: 260).isActive = true
        pad.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32).isActive = true
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func label(_ kind: Kind) -> String {
        let index = blind.firstIndex(of: kind)!
        return revealed ? kind.rawValue.capitalized : ["Off", "X", "Y"][index]
    }

    @objc func twinChosen() { round = nil; runner.run(blind[twins.selectedSegment]) }

    @objc func reveal() {
        revealed = true
        for (index, kind) in blind.enumerated() { twins.setLabel(label(kind), forSegment: index) }
        rows = rows.map { row in blind.dropFirst().reduce(row) { $0.replacingOccurrences(of: $1 == blind[1] ? "| X " : "| Y ", with: "| \(label($1)) ") } }
        log.write("reveal X=\(blind[1].rawValue) Y=\(blind[2].rawValue)")
        refresh()
    }

    @objc func roundChosen(_ sender: NSButton) {
        let chosen = Round.allCases[sender.tag]
        round = chosen
        arrivals = []
        drags = 0
        pressesAtStart = runner.presses
        middlesAtStart = runner.middles
        refresh()
    }

    func record(_ arrival: Arrival) {
        guard round != nil else { return }
        arrivals.append(arrival)
        if round != .swipes, arrivals.count == clicksPerRound {
            // The twin's own line about the last press arrives through a pipe, just after the press itself.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { MainActor.assumeIsolated { self.finishRound() } }
        }
        refresh()
    }

    @objc func finishRound() {
        guard let finished = round else { return }
        round = nil
        let delays = arrivals.map(\.delayMs)
        let row = "\(trackpads.label(forSegment: trackpads.selectedSegment)!) | \(label(runner.kind)) | \(finished.rawValue): "
            + "middle \(arrivals.count { $0.button == 2 }), left \(arrivals.count { $0.button == 0 }), stray drags \(drags), "
            + "delay median \(ms(percentile(delays, 0.5))) p95 \(ms(percentile(delays, 0.95))) ms, "
            + "twin saw \(runner.presses - pressesAtStart) presses and sent \(runner.middles - middlesAtStart) middles"
        rows.append(row)
        log.write("round kind=\(runner.kind.rawValue) \(row)")
        refresh()
    }

    func refresh() {
        let middleRunning = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == middleAppID || $0.localizedName == "Middle" }
        let twin = switch runner.state {
        case "off": "No twin is running."
        case "ready": "Twin \(label(runner.kind)) is running: \(runner.presses) presses, \(runner.middles) Middle Clicks, \(runner.crashes) crashes, tap disabled \(runner.tapDisables) times."
        case "refused": "macOS refused the event tap. Allow Buffy Prototype in System Settings, quit it, and open it again."
        default: "Twin is \(runner.state)."
        }
        status.stringValue = (middleRunning ? "Quit Middle first: it converts the same clicks. " : "") + twin
        pad.text = round.map { "\($0.instruction)\n\(arrivals.count) arrived" } ?? "Choose a trackpad, a twin, and a round."
        results.stringValue = rows.joined(separator: "\n")
    }
}

/// Times clicks with a listen-only tap placed after the twin's, which leaves the display's refresh out of the figure.
final class Observer: Sendable {
    let seen = Mutex<[Int64: UInt64]>([:])

    func start() {
        let me = Unmanaged.passRetained(self).toOpaque()
        let address = UInt(bitPattern: me)
        Thread.detachNewThread {
            let mask: CGEventMask = 1 << CGEventType.leftMouseDown.rawValue | 1 << CGEventType.otherMouseDown.rawValue
            let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly, eventsOfInterest: mask, callback: { _, _, event, info in
                let now = uptimeNs()
                Unmanaged<Observer>.fromOpaque(info!).takeUnretainedValue().seen.withLock { $0[event.getIntegerValueField(.eventSourceUserData)] = now }
                return Unmanaged.passUnretained(event)
            }, userInfo: UnsafeMutableRawPointer(bitPattern: address))!
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
            CFRunLoopRun()
        }
    }
}

/// Posts synthetic clicks at the pad. Pins the twin's finger count to three, since touches can't be faked.
@MainActor final class Bench {
    let clicks: Int
    let passes: Int
    unowned let range: Range
    var delays: [Kind: [Double]] = [:]
    var middles: [Kind: Int] = [:]
    var footprints: [Kind: [UInt64]] = [:]
    var posted: [Int64: UInt64] = [:]
    var sent: [Kind: [Int64: UInt64]] = [:]
    let observer = Observer()
    let kinds: [Kind]
    var current = Kind.off

    init?(arguments: [String], range: Range) {
        guard arguments.count >= 4, arguments[1] == "--bench", let clicks = Int(arguments[2]), let passes = Int(arguments[3]) else { return nil }
        self.clicks = clicks
        self.passes = passes
        self.range = range
        kinds = arguments.count > 4 ? [Kind(rawValue: arguments[4])!] : Kind.allCases
    }

    func start() {
        observer.start()
        range.pad.onArrival = { arrival in
            guard let sent = self.posted.removeValue(forKey: arrival.tag) else { return }
            self.delays[self.current, default: []].append(Double(uptimeNs() - sent) / 1e6)
            if arrival.button == 2 { self.middles[self.current, default: 0] += 1 }
        }
        Task { await self.run() }
    }

    func run() async {
        try? await Task.sleep(for: .seconds(2))
        let centre = range.window.convertPoint(toScreen: range.pad.convert(NSPoint(x: range.pad.bounds.midX, y: range.pad.bounds.midY), to: nil))
        let point = CGPoint(x: centre.x, y: NSScreen.screens[0].frame.height - centre.y)
        var tag: Int64 = 0
        for pass in 0 ..< passes {
            for kind in pass.isMultiple(of: 2) ? kinds : kinds.reversed() {
                current = kind
                range.runner.run(kind, arguments: ["pinned"])
                while kind != .off, range.runner.state != "ready" {
                    guard range.runner.state != "refused" else { print("refused"); exit(3) }
                    try? await Task.sleep(for: .milliseconds(50))
                }
                try? await Task.sleep(for: .milliseconds(300))
                for _ in 0 ..< clicks {
                    tag += 1
                    let gesture = CGEvent(source: nil)!
                    gesture.type = CGEventType(rawValue: 29)!
                    gesture.post(tap: .cghidEventTap)
                    for type in [CGEventType.leftMouseDown, .leftMouseUp] {
                        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)!
                        event.setIntegerValueField(.eventSourceUserData, value: tag)
                        if type == .leftMouseDown { let now = uptimeNs(); posted[tag] = now; sent[kind, default: [:]][tag] = now }
                        event.post(tap: .cghidEventTap)
                    }
                    try? await Task.sleep(for: .milliseconds(4))
                }
                try? await Task.sleep(for: .milliseconds(300))
                if let kb = range.runner.footprintKB { footprints[kind, default: []].append(kb) }
            }
        }
        let seen = observer.seen.withLock { $0 }
        for kind in kinds {
            let through = (sent[kind] ?? [:]).compactMap { tag, at in seen[tag].map { Double($0 - at) / 1000 } }
            print("\(kind.rawValue): past the taps in µs, n \(through.count), median \(ms(percentile(through, 0.5))) p95 \(ms(percentile(through, 0.95))) p99 \(ms(percentile(through, 0.99))) max \(ms(through.max() ?? .nan))")
            let values = delays[kind] ?? []
            print("\(kind.rawValue): arrived \(values.count)/\(clicks * passes), middle \(middles[kind] ?? 0), "
                + "median \(ms(percentile(values, 0.5))) p95 \(ms(percentile(values, 0.95))) p99 \(ms(percentile(values, 0.99))) max \(ms(values.max() ?? .nan)) ms, "
                + "footprint_kb \(footprints[kind] ?? [])")
        }
        print("crashes \(range.runner.crashes), tap disabled \(range.runner.tapDisables), log \(range.log.url.path)")
        range.runner.stop()
        exit(0)
    }
}

let app = NSApplication.shared
let range = Range()
app.delegate = range
app.setActivationPolicy(.regular)
app.run()
