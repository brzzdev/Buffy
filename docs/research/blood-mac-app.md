# Can Blood build a background Mac app?

Research for [issue 5](https://github.com/brzzdev/Buffy/issues/5), done on 2026-12-31 with Blood 0.0.28, macOS SDK 27.3, and Apple clang 21 on Apple silicon.

## Short answer

Yes, as far as this can be tested without a permission. Blood 0.0.28 built a program with CGEventTap-style callbacks that keep state, run-loop timers, a second thread with its own run loop, CGEvent edits, NSEvent calls, and an Objective-C class. None of it needed any C or Objective-C of our own. The program also ran from inside an ad-hoc signed `.app` whose signature verified.

Nothing found here trips the language bar. Three things need care:

- **A trap kills the app.** A bounds error, an integer overflow, or a re-entrant state access inside a callback ends the process with exit code 101. `defer` does not run.
- **Menus and delegates need a local copy of `pkg/objc`.** The compiler refuses `objc.add_method` when `objc` is a fetched dependency. It works when `objc` is a workspace member.
- **Permissions need a stable signing identity.** This is a macOS rule and applies to any language. An ad-hoc signature is tied to one build.

A live event tap, real touches, and a day of use remain [untested](#untested).

## How to read this

- **Ran**: confirmed by a program compiled and run for this note.
- **Compiled**: type-checked and linked, and deliberately never run.
- **Read**: taken from docs or source, and not tried.
- **Untested**: unknown.

Blood links point at commit `c3b7430`, the [v0.0.28 release](https://github.com/anomalyco/blood/releases/tag/v0.0.28). Apple's C and Objective-C signatures come from the headers in the macOS 27.3 SDK (`CGEvent.h`, `CGEventTypes.h`, `CFRunLoop.h`, `IOHIDManager.h`, and `NSEvent.h`).

## Findings

| Question | Answer | Status |
|---|---|---|
| C callback with state, called from a run loop | Yes: `@c_fn` plus a `std.hot` box | Ran |
| `CGEventTapCreate` accepts the callback | Yes, and wrong signatures are refused | Compiled |
| Read and change CGEvent fields | Yes | Ran, on events in memory |
| IOKit | `IOHIDManagerCreate` and `IOHIDManagerSetDeviceMatching` work | Ran, without opening a device |
| NSEvent from a CGEvent | Yes | Ran |
| Read touches from an NSEvent | `allTouches` can be called and counted, also inside a callback | Ran, on an event with no touches |
| Threads | A worker ran its own run loop beside the main one | Ran |
| C or Objective-C of our own | None so far | Ran |
| Status item and menu target | The class works, and the status item code links | Ran and Compiled |
| Signed `.app` | Yes, bundled by hand | Ran |
| Config file | Yes, TOML into a typed struct | Ran |
| Faking system calls | Yes, with a `service` and a fake `layer` | Ran |
| CI on GitHub Actions | Blood has a setup action for macOS arm64 | Read |
| Pinning the compiler | Yes, and a mismatch is refused | Ran |

### Callbacks and state

- **Ran:** `@c_fn("name")` defines a C callback. A `@c_symbol("name")` entry in an `extern service` gives its address as a typed `std.ffi.CFn`. ([ffi.md](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/docs/guide/ffi.md#L22-L30), [cfn.blood](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/std/ffi/cfn.blood#L1-L20))
- **Ran:** Blood has no mutable globals. State lives in a `std.hot` box, whose `u64` handle travels through the callback's `userInfo` pointer. ([ffi.md](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/docs/guide/ffi.md#L22-L30), [hot.blood](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/std/hot.blood#L31-L48))
- **Ran:** the compiler checks both ends. It refused a timer callback passed to `CGEventTapCreate` (`type_mismatch`), and a declared signature that disagreed with the `@c_fn` it names (`extern_signature`).
- **Ran:** a callback cannot declare `fails`, and may only need `extern service`s. It must handle its own errors. ([ffi.md](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/docs/guide/ffi.md#L22-L30))
- **Read:** a null pointer passed to a non-optional handle traps, so the callback should take `Option<CGEventRef>`. ([ffi.md](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/docs/guide/ffi.md#L9-L20))
- **Read:** a plain box belongs to the thread that made it. `box_new_shared` can move between threads, one user at a time. The programs here only used plain boxes, one per thread. ([hot.blood](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/std/hot.blood#L31-L48))

### Speed and memory

These figures cover one call through a C function pointer. Each call updates the state, reads and rewrites one CGEvent field, and includes one extra field write by the test loop.

| Build | Time per call | Rounds |
|---|---|---|
| Release | 26 to 40 ns | 1 million and 20 million |
| `--dev` | 1.6 to 2.3 µs | 1 million |

**Ran:** peak memory was about 2.5 MB after both 1 million and 20 million calls. `leaks` found none in a running timer program, and none partway through a 20-million-call run with Blood's own memory cache turned off by [`BLOOD_RT_NOCACHE=1`](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/docs/blood-defaults.md#memory). This does not measure pointer lag, which needs a live tap and a Swift program to compare against.

### AppKit and touches

- **Ran:** `eventWithCGEvent:` turned an in-memory click into an NSEvent with the right type and button. An event with its type set to 29 (gesture) became an NSEvent, and `allTouches` returned an empty set. The same call worked inside a `@c_fn` that opened its own autorelease pool.
- **Ran:** calling `allTouches` on a click raises an Objective-C exception, which aborted the process with exit code 134. Check the event type first. `pkg/objc` can turn exceptions into Blood failures with `try_c_fn`, but in a standalone program an exception skips `defer`s inside the guarded body. ([try.blood](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/pkg/objc/try.blood#L139-L160))
- **Read:** `pkg/ui` has no `NSStatusItem` code. Its Mac shell does respect `LSUIElement`. ([shell_mac.m](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/pkg/ui/mac/shell_mac.m#L2718-L2726))

### How much C or Objective-C is needed

None for anything tried here. Blood declares C functions, Objective-C selectors, classes, and frameworks directly. ([ffi.md](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/docs/guide/ffi.md))

Classes made at run time, such as a menu item's target or an app delegate, are the exception to plan for:

- **Ran:** with `objc` as a workspace member, Blood registered an `NSObject` subclass whose method is a Blood function, and Objective-C called it.
- **Ran:** with the fetched `objc`, the same program is refused: `objc.add_method` needs `std.Unsafe`, "which an external dependency may never hold". The [security policy](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/.github/SECURITY.md#L27) states that rule.
- **Ran:** with the fetched `objc`, bare `blood check` and `blood lint` also fail, on seven helpers we never call. `blood check src`, `blood test`, and `blood build` pass. The [`objc` README](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/pkg/objc/README.md#L91) lists this as a known problem.

The fix is to copy `pkg/objc` into the repo as a workspace member. Blood is under the [MIT licence](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/LICENSE). The alternative is one small Objective-C file listed in `c_sources`, which [ffi.md](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/docs/guide/ffi.md#L5) supports and this note did not try.

### Threads

**Ran:** a forked task ran its own CFRunLoop and timer off the main thread while the main thread ran another. C functions called from a worker must be in a `shareable extern service`. ([ffi.md](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/docs/guide/ffi.md#L9), [concurrency.md](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/docs/guide/concurrency.md))

**Read:** `pkg/objc` has `dispatch_async_main_f` for handing work to the main thread. ([main_thread.blood](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/pkg/objc/main_thread.blood#L79-L88))

### Traps

**Ran:** in a normal program, each of these inside a run-loop callback printed a message and backtrace to stderr, then exited with code 101:

| Cause | Message |
|---|---|
| Reading past the end of a `Vec` | `bounds_check`, with file, line, index, and length |
| `u64` overflow | `integer_overflow`, with file and line |
| Opening a `std.hot` box that is already open | `requires_violation`, pointing into `std/hot.blood` |

- **Read:** exit code 101 is [documented](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/docs/guide/traps.md#L18), and traps skip `defer`. ([effects.md](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/docs/guide/effects.md)) Anything Buffy changes system-wide, such as cursor speed, would not be put back.
- **Ran:** macOS wrote no crash report for a trap, so Buffy must keep its own stderr. Release backtraces mostly show bare addresses, while `--dev` ones show names.
- **Read:** `try_with_box_mut` returns `.None` when a box is busy, which avoids the re-entry trap. ([hot.blood](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/std/hot.blood#L31-L48))
- **Ran:** a Blood static library behaves differently. A trap returns 0 to its C host, and the host keeps running. In an active tap's callback, 0 means "drop this event" (`CGEventTypes.h`). The state box was unusable afterwards, so the host would also have to rebuild the state.

The simplest plan is a normal program that a launch agent restarts. Whether macOS removes the tap cleanly when the process dies is untested.

### The `.app` bundle and signing

- **Ran:** Blood builds a plain executable. A folder with the binary and an `Info.plist` signed with `codesign --sign -` and the hardened runtime. `codesign --verify --strict` passed, the program ran from inside the bundle, and verification failed after the plist was altered. No bundling command appears in `blood --help`.
- **Ran:** the ad-hoc bundle's designated requirement was only a `cdhash`, meaning that exact build.
- **Read:** Apple says macOS "can't reliably track the identity" of unsigned or ad-hoc code between versions, so a granted permission may not survive a rebuild. Signing every build with the same certificate should avoid that. ([TN3127](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements))
- **Read:** programs need macOS 15.0 or newer by default, and the floor can go down to 14.4. ([blood-defaults.md](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/docs/blood-defaults.md#macos-version)) The built binary did report `minos 15.0`.
- **Read:** Intel Macs are cross-compile only, with no CI. ([targets.md](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/docs/targets.md#L11-L12))

| Output | Size |
|---|---|
| Test program, release | 437,894 bytes |
| Test program, `--dev` | 1,188,038 bytes |
| Status item program, release | 186,885 bytes |
| Whole `.app` | 436 KB |

### Config, tests, CI, and pinning

- **Ran:** `pkg/config` read a TOML file into a struct. A bad value named its key and line, and a missing file gave a clear error. ([README](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/pkg/config/README.md))
- **Ran:** logic that asks for a `service` can be tested with a fake `layer`, and `std.sys.MemFs` stands in for the disk. In-memory CGEvents worked in `blood test` with no permission. ([effects.md](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/docs/guide/effects.md), [testing.md](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/docs/guide/testing.md#L23-L30))
- **Read:** Blood publishes a [`setup-blood` action](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/.github/actions/setup-blood/action.yml) that installs the pinned version on macOS arm64. Whether the CGEvent and AppKit tests pass on a hosted runner is untested.
- **Ran:** `toolchain: "0.0.28"` in the manifest pins the compiler. A pin to a version that was not installed was refused, with exit code 2. `package.lock` pins packages by commit and hash. ([packages.md](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/docs/guide/packages.md#L67-L78))
- **Read:** Blood promises no compatibility before 1.0, and offers `blood rewrite` to migrate code. ([upgrading.md](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/docs/guide/upgrading.md#L3)) The [release list](https://github.com/anomalyco/blood/releases) shows ten versions, 0.0.19 to 0.0.28, between 22 and 30 December 2026. Upgrade on purpose, not automatically.
- **Read:** the ownership checker "still accepts some unsafe programs", so a memory bug in code that looks safe is possible. ([SECURITY.md](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/.github/SECURITY.md#L28))

## Against the language bar

| Blood loses if | Evidence so far |
|---|---|
| It can't receive or rewrite an event that Rust or Swift can | No sign of it. The callback, tap, and event calls compile, and rewriting works in memory. Live events are untested. |
| It adds lag | The callback itself takes under 0.1 µs in a release build. Real lag is untested. |
| It crashes, leaks, or drops events in a day because of Blood | Memory stayed flat over 20 million calls. A day of use is untested. Known ownership checker gaps make this the one to watch. |
| Its C or Objective-C goes beyond thin glue | None needed so far. |

## Untested

- Creating a real tap, receiving live events, and re-enabling a tap that macOS disabled.
- Reading real touches. The gesture event here was made by changing an event's type, and had none.
- Opening an IOHIDManager and receiving device input.
- Showing the status item and choosing something from its menu.
- Pointer and click lag against a Swift equivalent.
- A day of normal use, sleep and wake, and what happens to the tap when the process dies.
- Whether permissions survive a rebuild signed with a certificate.
- Notarisation, and tests on a hosted CI runner.

## Programs

These are the essential parts. Repeated bindings and output code are left out. No program created a tap, posted an event, or opened a device.

### Tap callback and event fields

```blood
namespace spike

@derive(Copy)
@repr(transparent) pub struct CGEventRef { priv raw: u64 }
@derive(Copy)
@repr(transparent) pub struct CFRef { priv raw: u64 }

pub const EVENT_LEFT_DOWN: u32 = 1
pub const EVENT_KEY_DOWN: u32 = 10
pub const EVENT_SCROLL: u32 = 22
pub const EVENT_OTHER_DOWN: u32 = 25
pub const EVENT_TAP_DISABLED_BY_TIMEOUT: u32 = 0xFFFF_FFFE
pub const FIELD_BUTTON_NUMBER: u32 = 3
pub const FIELD_SCROLL_DELTA_AXIS_1: u32 = 11
pub const FIELD_SOURCE_USER_DATA: u32 = 42
pub const FLAG_COMMAND: u64 = 0x10_0000

pub extern service Cg {
    fn tap_create(location: u32, place: u32, options: u32, mask: u64, callback: std.ffi.CFn<fn(u64, u32, Option<CGEventRef>, u64) -> Option<CGEventRef>>, user_info: u64) -> Option<CFRef> = "CGEventTapCreate"
    fn tap_enable(tap: CFRef, enable: bool) = "CGEventTapEnable"
    fn event_create(source: Option<CFRef>) -> Option<CGEventRef> = "CGEventCreate"
    fn mouse_event(source: Option<CFRef>, kind: u32, move at: objc.CgPoint, button: u32) -> Option<CGEventRef> = "CGEventCreateMouseEvent"
    fn get_type(event: CGEventRef) -> u32 = "CGEventGetType"
    fn set_type(event: CGEventRef, kind: u32) = "CGEventSetType"
    fn get_int(event: CGEventRef, field: u32) -> i64 = "CGEventGetIntegerValueField"
    fn set_int(event: CGEventRef, field: u32, value: i64) = "CGEventSetIntegerValueField"
    fn get_flags(event: CGEventRef) -> u64 = "CGEventGetFlags"
    fn set_flags(event: CGEventRef, flags: u64) = "CGEventSetFlags"
    fn get_location(event: CGEventRef) -> objc.CgPoint = "CGEventGetLocation"
    fn release_event(event: CGEventRef) = "CFRelease"
    @c_symbol("spike_tap_callback")
    fn tap_callback() -> std.ffi.CFn<fn(u64, u32, Option<CGEventRef>, u64) -> Option<CGEventRef>>
}

pub struct TapState {
    pub seen: u64
    pub rewritten: u64
}

@c_fn("spike_tap_callback")
pub fn on_tap(proxy: u64, kind: u32, incoming: Option<CGEventRef>, state: u64) -> Option<CGEventRef> needs { Cg } {
    let rewrite = std.hot.with_box_mut<TapState, bool>(state) { mut s =>
        s.seen += 1
        let is_scroll = kind == EVENT_SCROLL
        if is_scroll { s.rewritten += 1 }
        is_scroll
    }
    let .Some(event) = incoming else { return .None }
    if kind == EVENT_LEFT_DOWN { return .None }
    if rewrite {
        let lines = Cg.get_int(event, FIELD_SCROLL_DELTA_AXIS_1)
        Cg.set_int(event, FIELD_SCROLL_DELTA_AXIS_1, -lines * 5)
    }
    .Some(event)
}

pub fn install_tap(state: u64) -> Option<CFRef> needs { Cg } {
    Cg.tap_create(0, 0, 0, 0x240_0000, Cg.tap_callback(), state)
}
```

```blood
namespace spike

test "the tap callback rewrites scrolls, drops left clicks, and keeps its counts" {
    provide { Cg } {
        let state = std.hot.box_new(TapState { seen: 0, rewritten: 0 })
        defer std.hot.box_drop<TapState>(state)
        let .Some(event) = Cg.event_create(.None) else { assert false; return }
        defer Cg.release_event(event)
        Cg.set_type(event, EVENT_SCROLL)
        Cg.set_int(event, FIELD_SCROLL_DELTA_AXIS_1, 2)

        let .Some(kept) = on_tap(0, EVENT_SCROLL, .Some(event), state) else { assert false; return }
        assert Cg.get_int(kept, FIELD_SCROLL_DELTA_AXIS_1) == -10
        assert on_tap(0, EVENT_LEFT_DOWN, .Some(event), state) is .None
        assert on_tap(0, EVENT_KEY_DOWN, .Some(event), state) is .Some(_)

        assert std.hot.with_box<TapState, u64>(state) { s => s.seen } == 3
        assert std.hot.with_box<TapState, u64>(state) { s => s.rewritten } == 1
        assert on_tap(0, EVENT_TAP_DISABLED_BY_TIMEOUT, .None, state) is .None
        if false { let _ = install_tap(state) }
    }
}

test "fields on an unposted mouse event can be read and changed" {
    provide { Cg } {
        let .Some(event) = Cg.mouse_event(.None, EVENT_OTHER_DOWN, objc.CgPoint.new(12.0, 34.0), 4) else { assert false; return }
        defer Cg.release_event(event)
        assert Cg.get_type(event) == EVENT_OTHER_DOWN
        assert Cg.get_int(event, FIELD_BUTTON_NUMBER) == 4
        assert Cg.get_location(event) == objc.CgPoint.new(12.0, 34.0)
        Cg.set_int(event, FIELD_BUTTON_NUMBER, 2)
        Cg.set_int(event, FIELD_SOURCE_USER_DATA, 0x42554646)
        Cg.set_flags(event, FLAG_COMMAND)
        assert Cg.get_int(event, FIELD_BUTTON_NUMBER) == 2
        assert Cg.get_int(event, FIELD_SOURCE_USER_DATA) == 0x42554646
        assert Cg.get_flags(event) == FLAG_COMMAND
    }
}
```

Result: `picked=2 executed=2 passed=2 failed=0`.

### Run-loop timer, second thread, and traps

```blood
@c_fn("spike_timer_callback")
pub fn on_timer(timer: CFRef, state: u64) needs { Loop } {
    let finished = std.hot.with_box_mut<TimerState, bool>(state) { mut s =>
        s.fires += 1
        if s.fires == s.limit && s.fault != .None { trip(s.fault, state) }
        s.fires >= s.limit
    }
    if finished {
        Loop.timer_invalidate(timer)
        Loop.stop(Loop.current())
    }
}

priv fn trip(fault: Fault, state: u64) {
    let empty: Vec<u64> = []
    match fault {
        .None => {}
        .Bounds => { let _ = empty[state % 7] }
        .Overflow => { let _ = std.u64.MAX + state }
        .Reentry => std.hot.with_box_mut<TimerState, ()>(state) { mut s => s.fires += 1 }
    }
}

pub fn run_timer(limit: u64, fault: Fault) -> u64 needs { Loop, std.Unsafe } {
    let state = std.hot.box_new(TimerState { fires: 0, limit, fault })
    defer std.hot.box_drop<TimerState>(state)
    let context = TimerContext { version: 0, info: state, retain: std.ffi.CFn.null(), release: std.ffi.CFn.null(), describe: std.ffi.CFn.null() }
    let .Some(timer) = Loop.timer_create(.None, Loop.now(), 0.02, 0, 0, Loop.timer_callback(), context) else { return 0 }
    defer Loop.release(timer)
    Loop.add_timer(Loop.current(), timer, Loop.common_modes().read())
    Loop.run()
    std.hot.with_box<TimerState, u64>(state) { s => s.fires }
}
```

```blood
scope {
    let worker = fork { (run_timer(3, .None), Loop.on_main()) }
    let here = run_timer(6, .None)
    let (there, on_main) = worker.join_ok()
}
```

```text
timer fires=5
main fires=6 worker fires=3 worker_on_main=0

blood trap: bounds_check in spike:spike.trip at src/loop.blood:54: index 6 out of bounds for len 0
exit 101
```

### NSEvent and touches inside a callback

```blood
priv extern service AppKit {
    @objc_class("NSEvent") fn event_class() -> objc.ObjcClass
    @objc("eventWithCGEvent:") fn from_cg(cls: objc.ObjcClass, event: CGEventRef) -> Option<objc.Id<objc.AnyObj>>
    @objc("type") fn kind(event: objc.Id<objc.AnyObj>) -> u64
    @objc("buttonNumber") fn button(event: objc.Id<objc.AnyObj>) -> i64
    @objc("allTouches") fn touches(event: objc.Id<objc.AnyObj>) -> Option<objc.Id<objc.AnyObj>>
    @objc("count") fn count(set: objc.Id<objc.AnyObj>) -> u64
}

@c_fn("spike_touch_callback")
pub fn on_touch(proxy: u64, kind: u32, incoming: Option<CGEventRef>, state: u64) -> Option<CGEventRef> {
    let .Some(raw) = incoming else { return .None }
    let touches: u64 = provide { AppKit, objc.Runtime, objc.DarwinAutoreleasePool } {
        objc.with_autorelease_pool() { count_touches(raw) }
    }
    std.hot.with_box_mut<TouchState, ()>(state) { mut s =>
        s.events += 1
        s.touches = touches
    }
    incoming
}

priv fn count_touches(raw: CGEventRef) -> u64 needs { AppKit, objc.AutoreleasePool } {
    let .Some(event) = AppKit.from_cg(AppKit.event_class(), raw) else { return 0 }
    defer objc.end_autoreleased(move event)
    let .Some(set) = AppKit.touches(event) else { return 0 }
    defer objc.end_autoreleased(move set)
    AppKit.count(set)
}
```

```text
nsevent type=25 button=4
nsevent type=29 touches=0
touch callback events=1 kept=true
```

### Installing the tap (compiled, never run)

```blood
priv fn listen(state: u64) -> bool needs { Cg, Loop, Port, std.Unsafe } {
    let .Some(tap) = install_tap(state) else { return false }
    let .Some(source) = Port.source(.None, tap, 0) else { return false }
    Port.add(Loop.current(), source, Loop.common_modes().read())
    Cg.tap_enable(tap, true)
    Loop.run()
    true
}
```

### An Objective-C class made in Blood

This needs `pkg/objc` as a workspace member.

```blood
@c_fn("menu_quit")
pub fn on_quit(this: std.ffi.Ptr<u8>, selector: objc.ObjcSel, sender: u64) -> u64 { 42 }

priv fn target_class() -> Option<objc.ObjcClass> needs { Kit, objc.ClassRuntime, objc.Runtime, std.Unsafe } {
    let .Ok(builder) = objc.allocate_class(Kit.object_class(), "MenuTarget") else { return .None }
    let .Some(imp) = objc.Imp.from_c_fn(Kit.quit_callback()) else {
        objc.dispose_class(move builder)
        return .None
    }
    let added = objc.add_method(mut builder, objc.Runtime.sel_register(c"quit:"), imp, "Q@:@")
    if added is .Err(_) {
        objc.dispose_class(move builder)
        return .None
    }
    .Some(objc.register_class(move builder))
}

/// Compiled and linked, never run here: it would put an item in the menu bar.
priv fn show_status_item(target: objc.Id<objc.AnyObj>) needs { Kit, objc.ArcRuntime, objc.AutoreleasePool, objc.ObjcArc } {
    objc.with_autorelease_pool() {
        let bar = Kit.system_bar(Kit.bar_class())
        let item = Kit.status_item(bar, -1.0)
        let menu = Kit.new(Kit.menu_class())
        objc.with_id(menu) { m => Kit.set_menu(item, m) }
        objc.release(move menu)
        objc.end_autoreleased(move item)
        objc.end_autoreleased(move bar)
    }
}

pub fn main() -> u8 needs { std.sys.Env, std.sys.Stdio } {
    provide {
        std.Unsafe, Kit, objc.ClassRuntime, objc.Runtime, objc.ArcRuntime, objc.TryRuntime,
        objc.DarwinArc, objc.DarwinAutoreleasePool,
    } {
        let .Some(cls) = target_class() else { return 1 }
        let target = Kit.new(cls)
        defer objc.release(move target)
        let answer = objc.with_id(target) { t => Kit.perform(t, objc.Runtime.sel_register(c"quit:"), 0) }
        std.sys.Stdio.eprintln("Blood-made Objective-C class answered $answer")
        if std.sys.Env.arg(0) is .Some(_) { objc.with_id(target) { t => show_status_item(t) } }
    }
    0
}
```

Result: `Blood-made Objective-C class answered 42`.

### Config and a fake layer

```blood
@derive(config.Config)
pub struct Settings {
    @config.Config(key: "wheel.lines") lines: i64 = 1
    @config.Config(key: "wheel.reverse") reverse: bool = false
}

pub service Events {
    fn scroll_lines(event: u64) -> i64
    fn set_scroll_lines(event: u64, lines: i64)
}

pub fn load(path: str) -> Settings needs { std.sys.Fs } fails { config.Error } {
    config.Loader.new().with_toml_file(path).decode<Settings>()?
}

pub fn rewrite_scroll(event: u64, settings: Settings) needs { Events } {
    let step = if Events.scroll_lines(event) < 0 { -settings.lines } else { settings.lines }
    Events.set_scroll_lines(event, if settings.reverse { -step } else { step })
}
```

```blood
service Recorded { fn last() -> i64 }

layer FakeEvents(start: i64): Events, Recorded {
    let lines: std.sync.Atomic<i64> = std.sync.Atomic.new(start)
    fn scroll_lines(event: u64) -> i64 { lines.load(.SeqCst) }
    fn set_scroll_lines(event: u64, value: i64) { lines.store(value, .SeqCst) }
    fn last() -> i64 { lines.load(.SeqCst) }
}

test "an accelerated scroll becomes the configured number of lines, reversed" {
    provide { std.sys.MemFs } {
        std.sys.write_text("/buffy.toml", "[wheel]\nlines = 5\nreverse = true\n")?
        let settings = load("/buffy.toml")?
        provide { FakeEvents(17) } {
            rewrite_scroll(1, settings)
            assert Recorded.last() == -5
        }
    }
}
```

### Trap in a static library

`core_callback` reads past the end of an empty `Vec` when `kind` is 99.

```c
int main(void) {
    uint64_t state = core_new();
    printf("good=%llu code=%d\n", core_callback(0, 22, 7, state), (int)blood_last_trap_code());
    printf("trapped=%llu ", core_callback(0, 99, 7, state));
    printf("code=%d msg=%s\n", (int)blood_last_trap_code(), blood_last_trap_msg());
    printf("after=%llu ", core_callback(0, 22, 7, state));
    printf("code=%d seen=%llu\n", (int)blood_last_trap_code(), core_seen(state));
}
```

```text
good=7 code=0
trapped=0 code=4 msg=trap: bounds_check in core:core.callback at src/core.blood:16: index 0 out of bounds for len 0
after=0 code=5 seen=0
```

### Manifest and bundle

```blood
Package {
    name: "spike"
    entry: "spike.main"
    deps: [Dep { name: "objc", source: .Blood, allow_ffi: true }]
    ffi: Ffi {
        symbols: [
            "CFAbsoluteTimeGetCurrent",
            "CFMachPortCreateRunLoopSource",
            "CFRelease",
            "CFRunLoop*",
            "CGEvent*",
            "IOHIDManager*",
            "NSEvent",
            "allTouches",
            "buttonNumber",
            "count",
            "eventWithCGEvent:",
            "kCF*",
            "pthread_main_np",
            "spike_*",
            "@indirect",
            "type",
        ]
        macos: Link { frameworks: ["AppKit", "CoreFoundation", "CoreGraphics", "IOKit"] }
    }
}
```

```sh
blood pkg lock
blood build -o spike
mkdir -p Spike.app/Contents/MacOS
install -m 755 spike Spike.app/Contents/MacOS/Spike
# Info.plist sets CFBundleExecutable, CFBundleIdentifier, CFBundlePackageType, and LSUIElement
cp Info.plist Spike.app/Contents/Info.plist
codesign --force --sign - --options runtime --timestamp=none Spike.app
codesign --verify --strict --verbose=2 Spike.app
```

```text
Spike.app: valid on disk
Spike.app: satisfies its Designated Requirement
```
