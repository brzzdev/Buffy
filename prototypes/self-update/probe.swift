// PROTOTYPE, throw away. Drives the app from outside: check, click, list, quit.
import AppKit

let bundleID = "dev.brzz.SimpleScroll.prototype"
let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)

let onArrival: CGEventTapCallBack = { _, kind, event, _ in
    print("arrived kind=\(kind.rawValue) button=\(event.getIntegerValueField(.mouseEventButtonNumber) + 1)")
    return Unmanaged.passUnretained(event)
}

func click() {
    let mask: CGEventMask = 1 << CGEventType.otherMouseDown.rawValue | 1 << CGEventType.otherMouseUp.rawValue
    guard let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
        eventsOfInterest: mask, callback: onArrival, userInfo: nil
    ) else { print("probe has no permission"); exit(3) }
    CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
    for kind in [CGEventType.otherMouseDown, .otherMouseUp] {
        let event = CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: CGPoint(x: 500, y: 400), mouseButton: CGMouseButton(rawValue: 5)!)!
        event.setIntegerValueField(.mouseEventButtonNumber, value: 5)
        event.post(tap: .cghidEventTap)
    }
    CFRunLoopRunInMode(.defaultMode, 1, false)
}

switch CommandLine.arguments.dropFirst().first {
case "check":
    DistributedNotificationCenter.default().postNotificationName(.init(bundleID + ".check"), object: nil, userInfo: nil, deliverImmediately: true)
case "click": click()
case "list": running.forEach { print($0.processIdentifier, $0.bundleURL?.path ?? "") }
case "quit": running.forEach { print($0.processIdentifier, $0.terminate()) }
default: print("check | click | list | quit"); exit(2)
}
