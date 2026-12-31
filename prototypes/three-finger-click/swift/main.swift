// PROTOTYPE, throw away. Turns a Three-Finger Click into a Middle Click.
// The Blood twin in ../blood/src/twin.blood does the same work in the same order.
import AppKit

struct Twin {
    var pinned = false
    var fingers = 0
    var holding = false
    var gestures = 0
    var presses = 0
    var middles = 0
    var worstNs: UInt64 = 0
    var ticks = 0
    var clickTap: CFMachPort?
    var gestureTap: CFMachPort?
}

nonisolated(unsafe) var twin = Twin()

func say(_ line: String) { FileHandle.standardError.write(Data((line + "\n").utf8)) }

/// macOS sends touchless events between real ones, so an empty set says nothing about the fingers.
func fingersDown(_ raw: CGEvent) -> Int? {
    guard let touches = NSEvent(cgEvent: raw)?.allTouches(), !touches.isEmpty else { return nil }
    return touches.count { $0.type == .indirect && !$0.phase.isDisjoint(with: [.began, .moved, .stationary]) }
}

let onGesture: CGEventTapCallBack = { _, kind, event, _ in
    if kind == .tapDisabledByTimeout || kind == .tapDisabledByUserInput {
        say("tap-disabled tap=gesture")
        if let tap = twin.gestureTap { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    let seen = autoreleasepool { fingersDown(event) }
    twin.gestures += 1
    if !twin.pinned, let seen { twin.fingers = seen }
    return Unmanaged.passUnretained(event)
}

let onClick: CGEventTapCallBack = { _, kind, event, _ in
    let entered = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    if kind == .tapDisabledByTimeout || kind == .tapDisabledByUserInput {
        say("tap-disabled tap=click")
        if let tap = twin.clickTap { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    let isDown = kind == .leftMouseDown
    let converts = isDown ? twin.fingers == 3 : twin.holding
    twin.holding = isDown && converts
    if isDown { twin.presses += 1 }
    if isDown && converts { twin.middles += 1 }
    if converts {
        event.type = isDown ? .otherMouseDown : .otherMouseUp
        event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(CGMouseButton.center.rawValue))
    }
    let took = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - entered
    twin.worstNs = max(twin.worstNs, took)
    if isDown {
        let age = entered > event.timestamp ? entered - event.timestamp : 0
        say("press fingers=\(twin.fingers) middle=\(converts) took_ns=\(took) age_ns=\(age)")
    }
    return Unmanaged.passUnretained(event)
}

let onTick: CFRunLoopTimerCallBack = { _, _ in
    if getppid() == 1 { CFRunLoopStop(CFRunLoopGetCurrent()) }
    twin.ticks += 1
    guard twin.ticks % 60 == 0 else { return }
    say("stats gestures=\(twin.gestures) presses=\(twin.presses) middles=\(twin.middles) worst_ns=\(twin.worstNs)")
}

twin.pinned = CommandLine.arguments.count > 1
if twin.pinned { twin.fingers = 3 }

// The tap created last runs first, and the click tap needs the count the gesture tap writes.
let clickMask: CGEventMask = 1 << CGEventType.leftMouseDown.rawValue | 1 << CGEventType.leftMouseUp.rawValue
let gestureMask: CGEventMask = 1 << NSEvent.EventType.gesture.rawValue
guard
    let clickTap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: clickMask, callback: onClick, userInfo: nil),
    let gestureTap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: gestureMask, callback: onGesture, userInfo: nil)
else { say("refused"); exit(3) }
twin.clickTap = clickTap
twin.gestureTap = gestureTap
CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, clickTap, 0), .commonModes)
CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, gestureTap, 0), .commonModes)
CFRunLoopAddTimer(CFRunLoopGetCurrent(), CFRunLoopTimerCreate(nil, 0, 1, 0, 0, onTick, nil), .commonModes)
say("ready")
CFRunLoopRun()
