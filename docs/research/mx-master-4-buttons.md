# How an app can see every MX Master 4 button

Research for [issue 2](https://github.com/brzzdev/Buffy/issues/2), checked on 31 December 2026 against the macOS 27.3 SDK. Nothing here was tested on the real mouse.

Each finding is marked:

- **Confirmed**: a primary source or a recording from an MX Master 4 says so directly.
- **Inferred**: it follows from confirmed facts, but no source states it.
- **Needs the mouse**: only the real device can settle it.

## Short answer

Use two routes at once.

1. **A system-wide event tap that can change events** covers the middle button, Back, Forward, the main wheel, and the thumb wheel. These arrive as ordinary mouse events.
2. **Logitech's HID++ protocol, sent through the Bolt receiver,** covers the gesture button, the wheel-mode button, and the Haptic Sense Panel. An app must first ask the mouse to report ("divert") each one. The mouse then sends press and release reports to the app and stops the button's built-in action.

Neither route needs root, a driver, or Logitech's software. One permission should cover both: the all-apps form of what macOS 27.3 calls System & App Protection Override, formerly Accessibility.

Diversion is temporary. An app must turn it on again whenever the mouse or receiver reconnects, and turn it off on a clean exit. If the app crashes, a diverted button can stay dead, even on another computer, until something clears it. For that reason, divert only those three buttons and leave both wheels alone.

SteerMouse's buttons 4 to 8 are almost certainly these five extra buttons, but which of 6, 7, and 8 is which needs the mouse.

## Which button uses which route

The control IDs, tasks, and flags below come from a [recording of an MX Master 4 on a Bolt receiver][ol-fixture]. A [separate dump of the same model][solaar-dump] lists the same nine controls.

| Control | HID++ ID | Can be diverted | Without diversion on macOS | Route for Buffy |
|---|---|---|---|---|
| Left, right | `0x0050`, `0x0051` | No | Mouse events, `CGEvent` buttons 0 and 1 | Event tap |
| Middle (wheel click) | `0x0052` | Yes | Button 2 | Event tap |
| Back | `0x0053` | Yes | Button 3 | Event tap |
| Forward | `0x0056` | Yes | Button 4 | Event tap |
| Gesture button | `0x00C3` | Yes | Probably ⌘Tab, not a mouse button (see below) | HID++ |
| Wheel-mode button (SmartShift) | `0x00C4` | Yes | Probably no event; the mouse changes its own wheel mode | HID++ |
| Haptic Sense Panel (thumb rest) | `0x01A0` | Yes | Unknown | HID++ |
| Virtual gesture button | `0x00D7` | Yes | Not a physical button | Leave alone |

- **Confirmed:** OpenLogi's event tap [maps `CGEvent` buttons 0 to 4][ol-buttons] to left, right, middle, Back, and Forward, and nothing higher. LinearMouse [treats the same five as native][lm-native] and never diverts them.
- **Confirmed on relatives, inferred here:** on an MX Master 3, the undiverted gesture button [acts as ⌘Tab][lm-504]. On a 3S, it [records as ⌘, and the wheel-mode button records nothing][lm-838]. The MX Master 4 probably does the same.
- **Confirmed:** the Haptic Sense Panel is a separate button from the gesture button. Its ID [is not in Logitech's published list][ol-panel] and was found by testing an MX Master 4 on a Bolt receiver.
- **Confirmed:** a LinearMouse contributor reports the panel [working on macOS 27.2 through a Bolt receiver][lm-807], including short and long presses. Another user's panel and gesture button [did nothing at first][lm-1418], then the panel worked after a restart. LinearMouse's author put that down to the device needing a moment to initialise.

### SteerMouse's numbering

- **Confirmed:** SteerMouse has [supported the MX Master 4 since version 5.7.7][steermouse]. Its helper app contains the symbols `logitechMXMaster4EnableButton` and `logitechMXMaster4DeviceControl:pressed:`, and imports both `IOHIDDeviceSetReport` and `CGEventTapCreate`. This came from listing imports and strings with `nm` and `strings`, not from decompiling.
- **Inferred:** it uses the same two routes. Its extra buttons 4 to 8 number five, and the mouse has exactly five physical buttons beyond left, right, and middle: Back, Forward, gesture, wheel mode, and panel.
- **Inferred:** button 4 is Back and 5 is Forward, because SteerMouse counts from 1 and `CGEvent` counts from 0.
- **Needs the mouse:** which of the gesture button, wheel-mode button, and panel is 6, 7, and 8.

## Turning HID++ reporting on

The receiver is USB device `046D:C548`. It has a vendor-defined interface on usage page `0xFF00`, apart from its mouse and keyboard ones. LinearMouse [opens that interface without seizing it][lm-open], so the mouse keeps working normally.

1. Find the receiver slot the mouse is paired to. HID++ messages carry the [slot as their device index][cpg].
2. Ask the root feature for the index of feature `0x1B04`. It was 13 (`0x0D`) in both dumps, but [should be looked up][cpg], since the index belongs to the device's own table.
3. Read each control's current reporting, then call function 3, `setCidReporting`, with the control ID and flags `0x03` ("divert" and "divert is valid"). [LinearMouse sends exactly this][lm-divert].
4. Listen for event 0. It carries [up to four control IDs that are currently pressed][x1b04], so a release is an ID disappearing from the list.

**Confirmed:** Logitech's specification says diverting a control [suppresses its built-in action and reports it to software instead][x1b04]. A diverted button cannot also produce its ordinary event, which matters for Back and Forward: leave them undiverted, because they must stay unchanged without ⌘.

Two apps should not manage the same mouse. OpenLogi [does not support running beside Logi Options+][ol-coexist]. **Inferred:** Buffy and SteerMouse would also fight over the three buttons, so test with SteerMouse quit.

## Does it survive sleep, reconnecting, and switching computers?

No route can rely on it surviving. The sources also disagree about when the mouse forgets.

- **Confirmed:** Logitech calls the setting temporary. It is [reset by a "HID++ configuration reset"][x1b04].
- **Confirmed in code:** OpenLogi says wireless mice [drop it when they power-cycle][ol-wake], in which it includes idle sleep, the power switch, and changing computer. It turns diversion on again at every reconnection notice (feature `0x1D4B`, which [the MX Master 4 has][solaar-features]), after a 200 ms pause.
- **Contradicting that:** OpenLogi's own design notes say the setting [survives the app dying and crosses to other computers][ol-ram]. Solaar says diverted buttons [stay diverted when the mouse leaves its computer][solaar-issues], until it is switched off and on. One MX Master 4 user moved the receiver between computers with a USB switch and [lost the wheel on the second one][ol-2483]. They suspected a leftover wheel diversion but had not proved it.
- **Confirmed:** timing goes wrong in practice. Solaar can [miss a sleeping mouse at start-up and never try again][solaar-3377]. LinearMouse has an open report of the gesture button [staying dead after the receiver reattaches][lm-1461].

What Buffy should do, **inferred** from those failures:

- On launch, wake, receiver arrival, or a reconnection notice, look up the feature again, read the three controls, and divert them. Retry if the mouse is asleep.
- Treat a button as released if the connection drops while it is held.
- Undivert on quit and before sleep, as [LinearMouse does][lm-sleep].
- On launch, clear leftover diversions on the controls Buffy does not use. OpenLogi [does this][ol-ram] to recover from crashes.
- Never divert pointer movement ("raw XY"). A leftover one [stopped the pointer on a second Mac][ol-917] that had never run the app.

If the app dies with only these three buttons diverted, the pointer, clicks, and scrolling still work.

## Telling the wheels apart

- **Confirmed:** `CGEvent` puts vertical and horizontal scrolling in separate fields: `kCGScrollWheelEventDeltaAxis1` and `kCGScrollWheelEventDeltaAxis2` (`CGEventTypes.h`, macOS 27.3 SDK).
- **Confirmed:** Apple's HID driver turns the standard horizontal-pan control into [horizontal scrolling][apple-pan]. The MX Master 4's thumb wheel already scrolls horizontally in steps [before any diversion][lm-1587], according to a LinearMouse user on Bluetooth.
- **Inferred:** a vertical event from this mouse is the main wheel, and a horizontal one is the thumb wheel. Buffy can discard thumb-wheel events unless ⌘ is held, and rewrite them when it is.
- **Needs the mouse:** whether one event ever carries both axes, and whether holding ⇧ makes the main wheel look horizontal at the tap.

HID++ can also divert the thumb wheel (feature `0x2150`) and the main wheel (`0x2121`). The MX Master 4 [has both][solaar-features]. Diversion gives finer movement and removes any doubt about the source, but a crash would leave a wheel dead. Buffy scrolls a fixed number of lines per step, so it does not need the finer movement.

The mouse can also [reverse its main wheel itself][x2121]. Buffy does not need that either, as the tap can reverse events without changing the mouse.

## Telling the mouse from a trackpad

- **Confirmed:** each hardware `CGEvent` can be traced to the device that sent it. `CGEventCopyIOHIDEvent` followed by `IOHIDEventGetSenderID` gives an I/O Registry ID, from which the vendor, product, and name can be read. [LinearMouse][lm-sender] and [OpenLogi][ol-sender] both do this. Mac Mouse Fix reads [undocumented event field 87][mmf-sender] instead.
- **Confirmed:** both functions are exported by the macOS 27.3 SDK's `.tbd` files but have no public header. They are private API. That rules out the Mac App Store, which v1 does not target, and a macOS update could break them.
- **Confirmed:** through the receiver, the sender is [`USB Receiver`, vendor 1133 (`046D`), product 50504 (`C548`)][ol-917], not "MX Master 4". That recording was of an MX Anywhere 3S. If two mice share one receiver, [their events cannot be told apart][lm-receiver].
- **Confirmed:** scroll phase alone is not a safe test. OpenLogi found that a [free-spinning Logitech wheel can set it][ol-phase], as a trackpad does.
- **Confirmed on another mouse:** some events arrive with no sender. OpenLogi saw this for the [extra buttons of an MX Anywhere 3 over Bluetooth][ol-senderless]. Buffy should pass an unidentified event through unchanged.

HID++ button reports need none of this, because each names its receiver slot.

## Permissions

| Route | What it needs |
|---|---|
| Event tap that changes or blocks events | Accessibility, for all apps |
| Posting events, such as a shortcut | Accessibility, for all apps |
| Event tap that only listens | Input Monitoring, or Accessibility |
| Opening the receiver's mouse or keyboard interface | Input Monitoring, or Accessibility |
| Opening the receiver's vendor interface for HID++ | Probably none; either permission covers it |

- **Confirmed:** an Apple engineer says Accessibility [intentionally grants both posting and listening][apple-dts], and that they cannot think of an app that would need both permissions.
- **Confirmed:** Apple's HID source asks for Input Monitoring only when a device [presents as a keyboard, mouse, or touchpad][apple-tcc]. **Inferred:** the receiver's vendor interface is exempt. That source is from April 2026, before macOS 27.
- **Conflicting report:** OpenLogi says [every device needs Input Monitoring][ol-perm]. It opens more than the receiver, and the Accessibility grant should cover Buffy either way.

### What changed in macOS 27.3

- **Confirmed:** Apple [split the old permission in two][apple-273]: "System & App Protection Override" and a new "Accessibility" meant for assistive apps. Users can now limit an app to chosen apps, and macOS shows an indicator while the permission is in use. Existing grants carry over.
- **Confirmed by LinearMouse:** Buffy's kind of event tap [needs the all-apps form][lm-1562]. Choosing individual apps [is not enough][lm-perm].
- **Confirmed:** `AXIsProcessTrusted()` can now return true when only some apps are allowed. The new `kAXTrustedCheckTargetAllApplications` option asks about all of them (`AXUIElement.h`, macOS 27.3 SDK).
- **Confirmed:** `CGEvent.h` still says only root can place a tap at `kCGHIDEventTap`. That is out of date: LinearMouse [does it as an ordinary app][lm-tap].

## How other projects handle this mouse

| Project | Approach | Use to Buffy |
|---|---|---|
| [LinearMouse][lm] (Swift, MIT) | Event tap, plus HID++ for the three special buttons | The closest match to the design above |
| [OpenLogi][ol] (Rust, MIT or Apache-2.0) | Event tap, plus HID++ for any changed button | Has MX Master 4 recordings and the fullest reconnect handling. Its [HID++ library is 0BSD][ol-hidpp] |
| [Solaar][solaar] (Python, Linux) | HID++ only | A second source for feature and control IDs |
| [Mac Mouse Fix][mmf] | Event tap only | Says it [cannot see every button][mmf-readme] on mice like this |

## To check on the real mouse

Quit SteerMouse first, except for the first check.

1. In SteerMouse, press each extra button and note its number. This settles 6, 7, and 8.
2. With nothing diverted, log what the tap receives from the gesture button, wheel-mode button, and panel, including any keyboard events.
3. Divert `0x00C3`, `0x00C4`, and `0x01A0`, and confirm that each gives one clean press and release, that ordinary events stop, and that the panel does not fire from a resting thumb.
4. Read the diversion back after: the mouse idling to sleep, the Mac sleeping, switching the mouse off and on, unplugging the receiver, and switching to the other Mac and back.
5. Kill the app with the buttons diverted and see what clears them. Check the other Mac too.
6. Log both wheels, slow and fast, in ratchet and free-spin modes, with and without ⌘ and ⇧. Look for mixed axes, phase values, and how many events make one step.
7. Confirm that every event from the mouse has a sender ID of `046D:C548`, and that trackpad events do not.
8. On macOS 27.3, confirm that the all-apps grant alone allows the tap, posting, and opening the vendor interface, with Input Monitoring off.

## What this means for the map

- **New decision:** v1 needs a small HID++ client. Only Back, Forward, and the wheels work without one, so buttons 6 to 8 depend on it. Whether Blood can hold it as "thin glue" is a language question: it needs IOKit HID calls, a run-loop callback, and byte-level messages.
- **New decision:** what to do about button 8, which is bound to nothing. If it is the panel or gesture button, leaving it undiverted may let its built-in action through, so "nothing" may mean diverting it and ignoring it.
- **For the cursor-speed ticket:** LinearMouse has an open report that macOS 27.3 [changed the acceleration method for Bolt receiver mice][lm-1580], making the same settings move faster.

[apple-273]: https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes
[apple-dts]: https://developer.apple.com/forums/thread/828052
[apple-pan]: https://github.com/apple-oss-distributions/IOHIDFamily/blob/777ccd9698845aadf711e32d843c8c9b777431d9/IOHIDFamily/IOHIDEventDriver.cpp#L4309-L4313
[apple-tcc]: https://github.com/apple-oss-distributions/IOHIDFamily/blob/777ccd9698845aadf711e32d843c8c9b777431d9/IOHIDFamily/IOHIDDevice.cpp#L527-L531
[cpg]: https://github.com/Logitech/cpg-docs/blob/f9107a4e3190d798f9be8c5d596f255f5e5741d2/hidpp20/README.rst
[lm]: https://github.com/linearmouse/linearmouse/tree/ea144ebd05ef467a9f02af2870c97c12af71f2f2
[lm-1418]: https://github.com/linearmouse/linearmouse/issues/1418
[lm-1461]: https://github.com/linearmouse/linearmouse/issues/1461
[lm-1562]: https://github.com/linearmouse/linearmouse/issues/1562#issuecomment-7839141055
[lm-1580]: https://github.com/linearmouse/linearmouse/issues/1580
[lm-1587]: https://github.com/linearmouse/linearmouse/issues/1587
[lm-504]: https://github.com/linearmouse/linearmouse/issues/504
[lm-807]: https://github.com/linearmouse/linearmouse/issues/807#issuecomment-6591737216
[lm-838]: https://github.com/linearmouse/linearmouse/issues/838
[lm-divert]: https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/LinearMouse/Device/VendorSpecific/Logitech/HIDPP/LogitechHIDPPDeviceMetadataProvider.swift#L4870-L4887
[lm-native]: https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/LinearMouse/Device/VendorSpecific/Logitech/HIDPP/LogitechHIDPPDeviceMetadataProvider.swift#L99-L106
[lm-open]: https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/LinearMouse/Device/VendorSpecific/Logitech/HIDPP/LogitechHIDPPDeviceMetadataProvider.swift#L1726-L1758
[lm-perm]: https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/ACCESSIBILITY.md
[lm-receiver]: https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/Documentation/Configuration.md#devices-behind-a-receiver
[lm-sender]: https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/LinearMouse/Device/DeviceManager.swift#L926-L936
[lm-sleep]: https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/LinearMouse/Device/VendorSpecific/Logitech/HIDPP/LogitechHIDPPDeviceMetadataProvider.swift#L3612-L3628
[lm-tap]: https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/LinearMouse/EventTap/EventTap.swift#L105-L112
[mmf]: https://github.com/noah-nuebling/mac-mouse-fix/tree/0b0882d8f4fdb1d967f220d4a6b76b44204f79ca
[mmf-readme]: https://github.com/noah-nuebling/mac-mouse-fix/blob/0b0882d8f4fdb1d967f220d4a6b76b44204f79ca/Readme.md?plain=1#L195-L198
[mmf-sender]: https://github.com/noah-nuebling/mac-mouse-fix/blob/0b0882d8f4fdb1d967f220d4a6b76b44204f79ca/Helper/Utility/EventUtility.m#L107-L120
[ol]: https://github.com/AprilNEA/OpenLogi/tree/718a55ee2ae58e29390be9b948620922463bbc3d
[ol-2483]: https://github.com/AprilNEA/OpenLogi/issues/2483
[ol-917]: https://github.com/AprilNEA/OpenLogi/issues/917
[ol-buttons]: https://github.com/AprilNEA/OpenLogi/blob/718a55ee2ae58e29390be9b948620922463bbc3d/crates/openlogi-hook/src/macos/translate.rs#L21-L30
[ol-coexist]: https://github.com/AprilNEA/OpenLogi/blob/718a55ee2ae58e29390be9b948620922463bbc3d/docs/DECISIONS.md?plain=1#L150
[ol-fixture]: https://github.com/AprilNEA/OpenLogi/blob/718a55ee2ae58e29390be9b948620922463bbc3d/fixtures/devices/mx-master-4-001/cases/reprogrammable-controls.json#L32-L84
[ol-hidpp]: https://github.com/AprilNEA/OpenLogi/blob/718a55ee2ae58e29390be9b948620922463bbc3d/crates/openlogi-hidpp/README.md?plain=1#L8
[ol-panel]: https://github.com/AprilNEA/OpenLogi/blob/718a55ee2ae58e29390be9b948620922463bbc3d/crates/openlogi-device/src/reprog_controls.rs#L59-L71
[ol-perm]: https://github.com/AprilNEA/OpenLogi/blob/718a55ee2ae58e29390be9b948620922463bbc3d/crates/openlogi-hid/src/permissions.rs#L1-L12
[ol-phase]: https://github.com/AprilNEA/OpenLogi/blob/718a55ee2ae58e29390be9b948620922463bbc3d/crates/openlogi-hook/src/macos/translate.rs#L263-L272
[ol-ram]: https://github.com/AprilNEA/OpenLogi/blob/718a55ee2ae58e29390be9b948620922463bbc3d/docs/DECISIONS.md?plain=1#L64-L92
[ol-sender]: https://github.com/AprilNEA/OpenLogi/blob/718a55ee2ae58e29390be9b948620922463bbc3d/crates/openlogi-hook/src/macos/sender.rs#L21-L55
[ol-senderless]: https://github.com/AprilNEA/OpenLogi/blob/718a55ee2ae58e29390be9b948620922463bbc3d/crates/openlogi-hook/src/macos/translate.rs#L36-L46
[ol-wake]: https://github.com/AprilNEA/OpenLogi/blob/718a55ee2ae58e29390be9b948620922463bbc3d/crates/openlogi-device/src/session/capture.rs#L284-L288
[solaar]: https://github.com/pwr-Solaar/Solaar/tree/e7304c4c451cc9bb4f206a914844525e67856a28
[solaar-3377]: https://github.com/pwr-Solaar/Solaar/issues/3377
[solaar-dump]: https://github.com/pwr-Solaar/Solaar/blob/e7304c4c451cc9bb4f206a914844525e67856a28/docs/devices/MX%20Master%204.text
[solaar-features]: https://github.com/pwr-Solaar/Solaar/blob/e7304c4c451cc9bb4f206a914844525e67856a28/docs/devices/MX%20Master%204.text
[solaar-issues]: https://github.com/pwr-Solaar/Solaar/blob/e7304c4c451cc9bb4f206a914844525e67856a28/docs/issues.md?plain=1#L55-L59
[steermouse]: https://plentycom.jp/en/steermouse/download.php
[x1b04]: https://lekensteyn.nl/files/logitech/x1b04_specialkeysmsebuttons.html
[x2121]: https://lekensteyn.nl/files/logitech/x2121_hires_wheel.pdf
