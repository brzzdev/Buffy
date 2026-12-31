# Cursor speed for one mouse

Research for [issue 3](https://github.com/brzzdev/Buffy/issues/3), done on 2026-12-31 against macOS 27.3.1.

## Short answer

- **Yes, one mouse can have its own cursor speed.** macOS keeps cursor settings on each pointing device's HID service. Buffy finds the mouse's service and sets two numbers on it: `HIDPointerResolution` (sensitivity), then `HIDMouseAcceleration` (acceleration). The trackpads have separate services, so they are untouched.
- **It needs private functions.** The functions that write a property are public, but the public kind of client isn't allowed to set the resolution. LinearMouse uses `IOHIDEventSystemClientCreate`, which IOKit exports but the SDK doesn't declare. SteerMouse imports it too.
- **SteerMouse's numbers convert directly.** `HIDPointerResolution = 2000 − Sensitivity`, and `HIDMouseAcceleration = Acceleration`, both multiplied by 65,536. The first is a strong inference from the vendor's own published graph. The second is a weaker one. One read of the real mouse settles both.
- **The setting lasts until the device goes away.** Quitting the app doesn't undo it. Unplugging the receiver or restarting the Mac does. Buffy has to set it again when the device appears, after wake, and after someone moves the system's tracking speed slider, and put the old values back when it quits.
- **No permission seems to be needed for this feature.** Buffy's event tap needs one anyway.
- **macOS 27.3 changed the acceleration curve for mice on a Logi Bolt receiver.** The same two numbers can now feel different from macOS 27.2. A third property, `HIDPointerAccelerationAlgorithm`, picks the curve.

## How sure each part is

- **Confirmed**: read in Apple's source, the SDK, or a file shipped with macOS, or stated by the project that owns the code.
- **Inferred**: follows from confirmed facts, but nobody has shown it directly.
- **Reported**: a third party says they saw it. I didn't repeat it.
- **Needs the real mouse**: only a test with the MX Master 4 can settle it.

No MX Master 4 was connected during this research, and no property was set on any device.

Apple's newest published source is IOHIDFamily-2238.120.5, from before macOS 27. macOS 27.3.1 ships a newer build of the same filter (2360.60.6). Its property names match the published source, but its code wasn't compared. Read "confirmed in source" below with that gap in mind.

## How macOS turns movement into cursor speed

A filter called `IOHIDPointerScrollFilter` runs for each pointing service and scales every movement report. All of this is **confirmed** in Apple's source.

| Property | What it does | Format |
|---|---|---|
| `HIDPointerResolution` | Counts per inch the curve assumes. **Lower is faster.** [Defaults to 400](https://github.com/apple-oss-distributions/IOHIDFamily/blob/e31e90a24c27ad6cbe981650d12a1a4124065b03/IOHIDEventSystemPlugIns/IOHIDPointerScrollFilter.cpp#L804-L812). | 16.16 fixed point |
| `HIDPointerAccelerationType` | [Names the property that holds this device's acceleration](https://github.com/apple-oss-distributions/IOHIDFamily/blob/e31e90a24c27ad6cbe981650d12a1a4124065b03/IOHIDEventSystemPlugIns/IOHIDPointerScrollFilter.cpp#L833-L852). The driver sets it to [`HIDMouseAcceleration` for a mouse](https://github.com/apple-oss-distributions/IOHIDFamily/blob/e31e90a24c27ad6cbe981650d12a1a4124065b03/IOHIDFamily/IOHIDEventDriver.cpp#L1594-L1596). | String |
| `HIDMouseAcceleration` | Tracking speed. Picks a curve, or a point between two curves. [A negative value turns scaling off](https://github.com/apple-oss-distributions/IOHIDFamily/blob/e31e90a24c27ad6cbe981650d12a1a4124065b03/IOHIDEventSystemPlugIns/IOHIDPointerScrollFilter.cpp#L860-L862), so sensitivity stops working too. | 16.16 fixed point |
| `HIDUseLinearScalingMouseAcceleration` | The system's "Pointer acceleration" switch, inverted. When it's on, [movement is multiplied by `HIDMouseAcceleration` and the resolution is ignored](https://github.com/apple-oss-distributions/IOHIDFamily/blob/e31e90a24c27ad6cbe981650d12a1a4124065b03/IOHIDEventSystemPlugIns/IOHIDPointerScrollFilter.cpp#L866-L886). | 0 or 1 |
| `HIDPointerAccelerationAlgorithm` | [0 is Apple's table, 1 is parametric curves, and 2 is the default](https://github.com/apple-oss-distributions/IOHIDFamily/blob/e31e90a24c27ad6cbe981650d12a1a4124065b03/IOHIDFamily/IOHIDKeys.h#L455-L485), which [uses parametric curves if the driver supplies any, and the table if not](https://github.com/apple-oss-distributions/IOHIDFamily/blob/e31e90a24c27ad6cbe981650d12a1a4124065b03/IOHIDEventSystemPlugIns/IOHIDPointerScrollFilter.cpp#L670-L695). | Integer |

`HIDPointerAcceleration` is the older, generic version of the mouse value. The filter [falls back to it only when it has no typed value and no mouse value](https://github.com/apple-oss-distributions/IOHIDFamily/blob/e31e90a24c27ad6cbe981650d12a1a4124065b03/IOHIDEventSystemPlugIns/IOHIDPointerScrollFilter.cpp#L840-L852), so Buffy can leave it alone.

### How the numbers combine

For a report that moves `v` counts, with resolution `R` and acceleration `A`:

```
cursor movement = curve_A(v × 67 / R) × 96 / 67
```

The 67 is a [fixed frame rate](https://github.com/apple-oss-distributions/IOHIDFamily/blob/e31e90a24c27ad6cbe981650d12a1a4124065b03/IOHIDEventSystemPlugIns/IOHIDAcceleration.hpp#L30-L31), and the scaling is the same in the [table](https://github.com/apple-oss-distributions/IOHIDFamily/blob/e31e90a24c27ad6cbe981650d12a1a4124065b03/IOHIDEventSystemPlugIns/IOHIDAccelerationAlgorithm.cpp#L386-L400) and [parametric](https://github.com/apple-oss-distributions/IOHIDFamily/blob/e31e90a24c27ad6cbe981650d12a1a4124065b03/IOHIDEventSystemPlugIns/IOHIDAccelerationAlgorithm.cpp#L211-L256) versions. **Confirmed.** Three things follow:

- Halving `R` makes the curve treat the mouse as moving twice as fast. The cursor goes faster, and acceleration starts sooner.
- At `A = 0` the curve is a straight line, and each count moves the cursor `96 / R`. That's 0.24 at the default of 400.
- `R` and `A` are independent. The system's tracking speed only changes `A`.

### Order matters

The resolution [isn't one of the properties that make the filter rebuild](https://github.com/apple-oss-distributions/IOHIDFamily/blob/e31e90a24c27ad6cbe981650d12a1a4124065b03/IOHIDEventSystemPlugIns/IOHIDPointerScrollFilter.cpp#L354-L419). Setting it alone does nothing until an acceleration property is set afterwards. **Confirmed** in source. [LinearMouse](https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/Modules/PointerKit/Sources/PointerKit/PointerDevice.swift#L414-L425) and [Mac Mouse Fix](https://github.com/noah-nuebling/mac-mouse-fix/blob/0b0882d8f4fdb1d967f220d4a6b76b44204f79ca/Helper/Core/PointerSpeed/Experiments/PointerSpeedExperiments2.m#L238) both found the same thing.

## The macOS 27.3 change

This affects the MX Master 4 on its USB receiver.

- A LinearMouse user [reports](https://github.com/linearmouse/linearmouse/issues/1580) that on macOS 27.3 a mouse on a Logi Bolt receiver moves faster than on 27.2 with the same settings. The receiver's mouse interface also declares a System Control collection, so it now matches Apple's keyboard driver entry, which supplies parametric curves. **Reported.**
- macOS 27.3.1 fits that. In `AppleUserHIDDrivers.dext`, the `HID Keyboard Driver` entry in `Info.plist` lists usage 1/128 (System Control) and carries ten `HIDAccelCurves`. **Confirmed.**
- The same report says that setting `HIDPointerAccelerationAlgorithm` to 0 brings the old behaviour back until the device reconnects. **Reported.**

The two curves differ enough to feel. These are cursor movements per report, calculated from Apple's published algorithms, the default table in the source, and the curves in macOS 27.3.1, at `R = 400` and `A = 0.6875`:

| Counts per report | Table | Parametric | Parametric ÷ table |
|---|---|---|---|
| 1 | 0.23 | 0.25 | 1.08 |
| 4 | 1.63 | 1.23 | 0.75 |
| 8 | 4.66 | 3.11 | 0.67 |
| 16 | 10.76 | 8.85 | 0.82 |
| 32 | 29.23 | 28.35 | 0.97 |
| 64 | 85.51 | 96.24 | 1.13 |

They also treat high accelerations differently:

- The table [keeps scaling past its last curve](https://github.com/apple-oss-distributions/IOHIDFamily/blob/e31e90a24c27ad6cbe981650d12a1a4124065b03/IOHIDEventSystemPlugIns/IOHIDAccelerationAlgorithm.cpp#L372-L378), so an acceleration of 20 is much faster than 3.
- The parametric version [stops at its last curve](https://github.com/apple-oss-distributions/IOHIDFamily/blob/e31e90a24c27ad6cbe981650d12a1a4124065b03/IOHIDEventSystemPlugIns/IOHIDAccelerationAlgorithm.cpp#L154-L165), which is index 3.0 in macOS 27.3.1. Anything above 3 behaves like 3.

Which curve this mouse gets, on each Mac, **needs the real mouse**.

## Which calls are public

| Call or property | Status |
|---|---|
| `IOHIDEventSystemClientCreateSimpleClient`, `IOHIDEventSystemClientCopyServices` | [Public](https://github.com/apple-oss-distributions/IOKitUser/blob/323ead896d04424f87184d8f6ff0cce811aab106/hidsystem.subproj/IOHIDEventSystemClient.h). **Confirmed.** |
| `IOHIDServiceClientCopyProperty`, `IOHIDServiceClientSetProperty`, `IOHIDServiceClientConformsTo`, `IOHIDServiceClientGetRegistryID` | [Public](https://github.com/apple-oss-distributions/IOKitUser/blob/323ead896d04424f87184d8f6ff0cce811aab106/hidsystem.subproj/IOHIDServiceClient.h). **Confirmed.** |
| `IOHIDEventSystemClientCreate`, `IOHIDEventSystemClientCreateWithType` | **Private.** In IOKit's list of exported symbols, but in none of the macOS 27.3 SDK's IOKit headers. **Confirmed.** |
| `IOHIDEventSystemClientSetMatchingMultiple`, `…RegisterDeviceMatchingCallback`, `…RegisterPropertyChangedCallback`, `…ScheduleWithRunLoop`, `…ScheduleWithDispatchQueue`, `…CopyServiceForRegistryID`, `IOHIDServiceClientRegisterRemovalCallback` | **Private**, in the same way. Useful for noticing connections and changes. **Confirmed.** |
| `HIDMouseAcceleration` | Public name, and in the [header of properties clients may set](https://github.com/apple-oss-distributions/IOHIDFamily/blob/e31e90a24c27ad6cbe981650d12a1a4124065b03/IOHIDFamily/IOHIDProperties.h#L29-L34). **Confirmed.** |
| `HIDPointerResolution`, `HIDUseLinearScalingMouseAcceleration`, `HIDPointerAccelerationAlgorithm` | Undocumented use. The names are in SDK headers, but not in that list. **Confirmed.** |

The public "simple" client isn't enough:

- Apple's source says simple clients have [a restricted set of properties](https://github.com/apple-oss-distributions/IOHIDFamily/blob/e31e90a24c27ad6cbe981650d12a1a4124065b03/HID/Headers/HIDEventSystemClient.h#L46-L49). **Confirmed.**
- Mac Mouse Fix found it [couldn't set the resolution](https://github.com/noah-nuebling/mac-mouse-fix/blob/0b0882d8f4fdb1d967f220d4a6b76b44204f79ca/Helper/Core/PointerSpeed/Experiments/PointerSpeedExperiments2.m#L198). MacShun found, on macOS 27, that it [couldn't set the linear switch](https://github.com/LingCore/MacShun/blob/d3b6d6cd0f590430d33f70031c648b374c5c9433/Sources/MacShun/Mouse/PointerAcceleration.swift#L34-L35). **Reported.**
- WinMouse's notes on macOS 27.0 give [the full list a simple client may set](https://github.com/anilmetin0/winmouse/blob/8728f849f5216203148aa9e3aa9afefce1b89042/docs/research/macos-hid.md#L182). It includes `HIDMouseAcceleration`, but none of the three in the last row above. **Reported.**

So public calls alone could set the acceleration for one mouse, but not the sensitivity. Private calls rule out the Mac App Store, which is already out of scope, and could break in any macOS update.

## Permissions

- Apple's source says "passive" clients [need no entitlement and can be used to set properties on HID services](https://github.com/apple-oss-distributions/IOHIDFamily/blob/e31e90a24c27ad6cbe981650d12a1a4124065b03/HID/Headers/HIDEventSystemClient.h#L35-L38). **Confirmed.** That describes entitlements, not the privacy prompts.
- LinearMouse's [entitlements](https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/LinearMouse/LinearMouse.entitlements) contain nothing about HID, and it ships this feature. **Confirmed.**
- WinMouse traced the call on macOS 27.0 and found [no privacy check on it](https://github.com/anilmetin0/winmouse/blob/8728f849f5216203148aa9e3aa9afefce1b89042/docs/research/macos-hid.md#L329). **Reported.**

So setting the cursor speed probably shows no prompt. A signed build with no permissions granted, on macOS 27.3, is the proof. That **needs the real mouse**.

Buttons and scrolling are different. A LinearMouse contributor found that an event tap that changes events needs what macOS 27.3 calls [System & App Protection Override](https://github.com/linearmouse/linearmouse/issues/1562#issuecomment-7839141055). **Reported.** Apple's [27.3 release notes](https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes) confirm the setting exists.

## How long the setting lasts

macOS stores the values in the [`HIDEventServiceProperties` dictionary on the device's service in the kernel](https://github.com/apple-oss-distributions/IOHIDFamily/blob/e31e90a24c27ad6cbe981650d12a1a4124065b03/IOHIDFamily/IOHIDEventService.cpp#L582-L604), not in the app and not on disk. **Confirmed** in source. The rest follows from that.

| Event | What happens to the speed | How sure |
|---|---|---|
| Buffy quits or crashes | Stays. Nothing puts it back. | **Inferred**, and supported by LinearMouse [restoring the values itself](https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/LinearMouse/Device/Device.swift#L807-L815) and Wind [repairing them after a crash](https://github.com/Maxaubert/Wind/blob/79edc1ad4e90ce94cbdf58bae8d106f55956df3c/mac/Sources/Wind/HIDGain.swift#L61-L74) |
| Receiver unplugged, or Mac restarted | Lost. The device comes back as a new service with default values. | **Reported** for [reconnecting](https://github.com/linearmouse/linearmouse/issues/1580) and [restarting](https://github.com/noah-nuebling/mac-mouse-fix/blob/0b0882d8f4fdb1d967f220d4a6b76b44204f79ca/Helper/Core/PointerSpeed/Experiments/PointerSpeedExperiments2.m#L208) |
| Mouse turned off and on, receiver left in | Probably stays, because the service belongs to the receiver. | **Needs the real mouse** |
| Sleep and wake | Stays if the receiver keeps its service, and is lost if macOS creates a new one. | **Needs the real mouse** |
| Log out and back in | The resolution probably stays. The acceleration may be replaced by the user's tracking speed. | **Needs the real mouse** |
| Someone moves the tracking speed slider | The acceleration is replaced. The resolution isn't. | **Inferred**: Apple's setter [writes to every service](https://github.com/apple-oss-distributions/IOKitUser/blob/323ead896d04424f87184d8f6ff0cce811aab106/hidsystem.subproj/IOEventStatusAPI.c#L222-L234), and Wind [saw the slider do it](https://github.com/Maxaubert/Wind/blob/79edc1ad4e90ce94cbdf58bae8d106f55956df3c/mac/Sources/Wind/HIDGain.swift#L118-L120) |

## How other projects do it

**LinearMouse** (MIT, and the best one to follow):

1. Creates the private client and [matches mice and pointers](https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/Modules/PointerKit/Sources/PointerKit/PointerDeviceManager.swift#L105-L145). The declarations it needs are in [one short header](https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/Modules/PointerKit/Sources/PointerKitC/include/IOKitSPIMac.h#L52-L69).
2. Sets the resolution, [limited to 10–1995](https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/Modules/PointerKit/Sources/PointerKit/PointerDevice.swift#L402-L425), then the acceleration, [limited to 0–40](https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/Modules/PointerKit/Sources/PointerKit/PointerDevice.swift#L463-L486).
3. Applies them again when a device [connects](https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/LinearMouse/Device/DeviceManager.swift#L850), when [one of the properties changes](https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/LinearMouse/Device/DeviceManager.swift#L168-L182), and after [wake or a user switch](https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/LinearMouse/AppDelegate.swift#L154-L196).
4. When it stops, restores the [resolution it first read and the system's current acceleration](https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/LinearMouse/Device/Device.swift#L756-L789).

It doesn't set the algorithm yet. That's the open request in [issue 1580](https://github.com/linearmouse/linearmouse/issues/1580).

**Mac Mouse Fix** has the same sequence, using `400 / sensitivity` [as the resolution](https://github.com/noah-nuebling/mac-mouse-fix/blob/0b0882d8f4fdb1d967f220d4a6b76b44204f79ca/Helper/Core/PointerSpeed/PointerSpeed.m#L183-L203), but the feature is switched off. Setting the values system-wide instead of per device [changed the trackpad too](https://github.com/noah-nuebling/mac-mouse-fix/blob/0b0882d8f4fdb1d967f220d4a6b76b44204f79ca/Helper/Core/PointerSpeed/Experiments/PointerSpeedExperiments2.m#L207).

**Wind** [checks the value every 100 ms while it's in use](https://github.com/Maxaubert/Wind/blob/79edc1ad4e90ce94cbdf58bae8d106f55956df3c/mac/Sources/Wind/HIDGain.swift#L118-L120), because it saw no notification when the slider or LinearMouse changed the acceleration. LinearMouse relies on that notification. Whether it arrives **needs the real mouse**.

**SteerMouse 5.8.3** appears to work the same way. Its background app imports `IOHIDEventSystemClientCreate` and `IOHIDServiceClientSetProperty`, and the callbacks for connections, property changes, wake, and user switches. It names `HIDPointerResolution`, `HIDMouseAcceleration`, and `HIDPointerAccelerationType`. It doesn't name `HIDPointerAccelerationAlgorithm`. **Confirmed** from its imported symbols and strings only, so what it does with them is **inferred**.

## Matching a SteerMouse setting

```
HIDPointerResolution = (2000 − Sensitivity) × 65536
HIDMouseAcceleration = Acceleration × 65536
```

For example, a Sensitivity of 1800 is a resolution of 200, and an Acceleration of 0.5 is written as 32768.

### Sensitivity

The vendor doesn't publish this formula. Three things point to it:

1. **The range fits exactly.** The [slider runs from 5 to 1990](https://plentycom.jp/en/images/product/steermouse/win_csr_speed.png), which gives 1995 to 10. LinearMouse independently limits the resolution to 10–1995.
2. **The default fits.** The vendor's screenshots show 1600 as the starting sensitivity, which gives Apple's default of 400.
3. **The vendor's graph fits.** SteerMouse's sister app CursorSense uses the same scale, and its [screenshot](https://plentycom.jp/en/images/product/cursorsense/win_main.png) plots five sensitivities at one acceleration. In Apple's formula, the curves should line up when each device distance is divided by the resolution. They do:

   | Sensitivity | Resolution by the formula | Device distance | Distance ÷ resolution | Cursor distance read off the graph |
   |---|---|---|---|---|
   | 1600 | 400 | 40 | 0.1 | 37.3 |
   | 1500 | 500 | 50 | 0.1 | 37.1 |
   | 1400 | 600 | 60 | 0.1 | 37.1 |
   | 1200 | 800 | 80 | 0.1 | 37.0 |

   I tried ten offsets between 1700 and 2200 across all five curves. 2000 fitted best, and 1990 was almost as good, but 1990 would make the top sensitivity a resolution of 0.

**Inferred**, with high confidence. The graph shows how the vendor models a trackpad, and isn't a reading of the property on a mouse.

### Acceleration

- The vendor says [tracking speed represents acceleration](https://plentycom.jp/en/cursorsense/), and its screenshots show 0.875, 0.5, and 3.0, which look like macOS tracking speeds. **Inferred**, with medium confidence, that the number is passed through unchanged.
- The maximum [went from 20 to 99 in version 5.6.2](https://plentycom.jp/en/steermouse/download.php). **Confirmed.** Both fit in the property's format, so no conversion is needed.
- Under the parametric curves, everything above 3 should feel the same. Under the table, it shouldn't.
- SteerMouse can also turn both settings off. That is probably an acceleration of −1, which LinearMouse [uses for the same thing](https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/Modules/PointerKit/Sources/PointerKit/PointerDevice.swift#L463-L467). **Inferred.**

### The safest way to match it

Skip the formula. While SteerMouse is running, read the mouse's live values and use those in Buffy. The same values on the same service give the same movement, whichever app wrote them.

The match also depends on the mouse's own DPI, which is stored in the mouse and isn't touched by any of these properties.

## Suggested approach for Buffy

1. Create the private client, and find services with Logitech's vendor ID, the receiver's product ID, and the mouse usage (1/2). The usage alone isn't enough, because a built-in trackpad can also report it.
2. Remember the current resolution, algorithm, and linear switch.
3. Set the linear switch to 0, the algorithm if we choose to pin it, the resolution, and the acceleration last.
4. Do it again when a matching service appears, after wake, after a user switch, and when a property-change notification arrives.
5. On quit, put back the remembered values and the system's current tracking speed.

Every step is a plain C call with CoreFoundation values, so it fits thin glue.

The service belongs to the receiver, so any other mouse paired to the same receiver would get the same speed. **Inferred.**

## What to check on the real mouse

The first four only read values. `hidutil` ships with macOS. 1133 is Logitech, and 50504 is the [Logi Bolt receiver](https://github.com/linearmouse/linearmouse/issues/1418).

1. **The formula.** With SteerMouse running, compare these with the numbers in its window. Divide by 65,536.

   ```sh
   hidutil property --matching '{"VendorID":1133,"ProductID":50504,"PrimaryUsagePage":1,"PrimaryUsage":2}' --get HIDPointerResolution
   hidutil property --matching '{"VendorID":1133,"ProductID":50504,"PrimaryUsagePage":1,"PrimaryUsage":2}' --get HIDMouseAcceleration
   ```

2. **The curve.** Run `hidutil dump services -f xml` and look under the mouse for `ServiceFilterDebug`, then `Pointer Accelerator`. The class is `IOHIDTableAcceleration` or `IOHIDParametricAcceleration`. Do this on both Macs, since they may run different versions of macOS.
3. **The linear switch.** Read `HIDUseLinearScalingMouseAcceleration` the same way. If it's 1, the sensitivity does nothing.
4. **What survives.** Read the values again after sleep, after turning the mouse off and on, after logging out, and after quitting SteerMouse. To test the storage rather than SteerMouse, repeat with a small test program that sets the values once and exits.
5. **Permission.** Run a signed test program with nothing granted, and check that it sets the resolution without a prompt.
6. **The trackpads.** Check that their speed doesn't change.
7. **The slider.** Move the system's tracking speed, and check whether the change notification arrives.
8. **Feel.** Quit SteerMouse, let Buffy set the same values, and compare.

## Decisions this raises

- **Which curve?** Buffy can leave the algorithm on the system's default or pin it. Leaving it matches what SteerMouse gives today on the same Mac. Pinning keeps the feel steady when macOS changes the default, and keeps both Macs the same. Suggested: check which curve feels right on both Macs, then pin that one.
- **Is a private call acceptable?** Sensitivity can't be set without one. Suggested: yes, since LinearMouse and SteerMouse depend on the same one.
- **What happens on a crash?** The speed stays as Buffy left it, which is harmless here. Suggested: do nothing special, and set it again at launch.
