# Permissions, signing, and login launch

Research for [issue 4](https://github.com/brzzdev/Buffy/issues/4), checked on 31 December 2026 against the macOS 27.3 SDK in Xcode 27.3.

Each claim is marked:

- **Confirmed**: an Apple document, header, or manual page says it, or the cited source code does it.
- **Reported**: developers or users observed it, and Apple hasn't documented it.
- **Inferred**: it follows from the evidence, but nobody cited here says it.
- **Untested**: Buffy needs to try it.

## Short answer

- **Permission:** Buffy needs **System & App Protection Override**, the macOS 27.3 name for what used to be Accessibility, with **Override System Protections** chosen for the whole Mac. The per-app choice doesn't work for an event tap. That one grant covers rewriting events, sending events, and reading trackpad touches.
- **A likely second permission:** if Buffy opens the mouse through IOKit, for example to read the MX Master 4's extra buttons, it probably also needs **Input Monitoring**. This is the main thing left to test.
- **Signing:** every build needs the same bundle identifier and the same signing identity, or each update loses the permission. Use Developer ID with notarisation if a paid Apple Developer membership is already available. Otherwise use one self-signed certificate. Ad-hoc signing is unsuitable.
- **Login and crashes:** put a LaunchAgent in the app bundle and register it with `SMAppService`. Set `KeepAlive` to restart Buffy only after an unsuccessful exit. Opening the main app as a login item doesn't restart it after a crash.
- **Updates:** copy builds by hand for v1. Sparkle and a Homebrew tap both add work that two Macs don't justify yet.

## Which permission each part needs

| What Buffy does | Permission on macOS 27.3 | Status |
|---|---|---|
| Change or drop events with an active tap (`defaultTap`) | System & App Protection Override, whole Mac | Confirmed that active taps need the Accessibility-type grant ([WWDC19][wwdc]). Reported that 27.3 needs the whole-Mac choice ([Mac Mouse Fix][mmf2147], [LinearMouse][lm1572]). |
| Send clicks, scrolling, and shortcuts with `CGEventPost` | The same grant | Confirmed for the Accessibility-type grant ([WWDC19][wwdc]). Reported for 27.3 ([Mac Mouse Fix][mmf2147]). |
| Watch key presses with a listen-only tap | Input Monitoring, if the app has no wider grant | Confirmed ([WWDC19][wwdc]). |
| Read trackpad touches from a gesture tap | The whole-Mac grant is enough | Confirmed in AltTab's source, explained below. |
| Read trackpad touches through the private MultitouchSupport framework | Unknown | Untested. [MiddleClick][mc-tap] reads touches this way, but its active click tap needs the Accessibility-type grant anyway. |
| Open a mouse with `IOHIDManager` or `IOHIDDevice` | Input Monitoring | Confirmed by [Apple's header][iohid]. Reported on 27.3 that the override grant doesn't cover it ([Mac Mouse Fix][mmf2147]). |

### Trackpad touches

AltTab creates two taps for gesture events at the HID level: a listen-only tap that reads the touches, and an active tap that can swallow them ([source][at-taps]). It treats either tap failing as a startup failure. It converts each event to an `NSEvent` and reads `allTouches()` ([source][at-touches]).

AltTab checks and requests the Accessibility-type grant and screen recording, and its Swift source never mentions Input Monitoring ([permission code][at-perm]). So the whole-Mac grant is enough for both of its taps. **Confirmed** from the source, not run here.

Whether a listen-only tap for gestures alone would work with Input Monitoring, or with no permission, is **untested**. Apple's [`CGEventTapCreate` documentation][tapcreate] only describes a restriction on key events. A LinearMouse contributor could create a listen-only tap with nothing granted, but didn't name its event types ([report][lm1562]). This doesn't affect v1, because turning a Three-Finger Click into a Middle Click needs an active tap.

AltTab uses a listen-only tap for touches because its earlier active tap delayed the cursor whenever a finger was down ([source][at-latency]). Buffy should do the same, and keep its active tap to clicks, buttons, and scrolling.

### The mouse's extra buttons

On 27.3, a Mac Mouse Fix contributor found that scrolling worked with only the override grant, while `IOHIDDeviceOpen` returned `kIOReturnNotPermitted` and button remapping did nothing. Granting Input Monitoring fixed it ([pull request][mmf2147], [a second report][mmf2140]).

Before 27.3, developers reported that the Accessibility grant also covered input monitoring ([forum thread][f122492]), so older advice may be wrong now.

Whether opening only the Logitech receiver's vendor-specific interface also needs Input Monitoring is **untested**. Apple's header makes no exception for it. If Buffy can get every Button from ordinary mouse events, it can avoid this permission.

### Asking and checking

- `AXIsProcessTrusted()` can return true when Buffy may control only one app. For the real answer, call `AXIsProcessTrustedWithOptions` with `kAXTrustedCheckOptionTargetBundleIdentifier` set to `kAXTrustedCheckTargetAllApplications`. Both constants are new in 27.3. **Confirmed** by `HIServices/AXUIElement.h` in the 27.3 SDK.
- With a per-app grant, `AXIsProcessTrusted()` returns true and `CGEventTapCreate` returns `NULL`. Mac Mouse Fix used that `NULL` and crashed in a loop ([explanation][mmf2147]). Buffy must check for it. **Reported.**
- `CGPreflightListenEventAccess` and `CGPreflightPostEventAccess` check without asking. The matching `CGRequest…` functions may show a prompt ([Apple][preflight]). **Confirmed.**
- On 27.3, requesting may not prompt or add the app to the list. Both [AltTab][at-request] and [LinearMouse][lm-settings] open System Settings instead of asking for a prompt. **Reported.**
- A running app can keep seeing an old answer after the grant changes. AltTab asks from [a fresh copy of itself][at-fresh], and LinearMouse [creates a test tap][lm-watchdog] every 10 seconds and restarts if it fails. **Confirmed** as what they do; Apple's header also says not to cache the result.
- Don't create a listen-only tap before the main grant exists. Moom's developer says a disabled Input Monitoring entry can break an app that otherwise has permission ([FAQ][moom-faq]). **Reported.**

macOS can also disable a tap that is slow to respond, and sends the callback an event saying so. `CGEventTapEnable` turns it back on. **Confirmed** by [Apple][tap-timeout] and `CoreGraphics/CGEvent.h`. LinearMouse also checks [every five seconds][lm-health].

## What changed in macOS 27

**27.0**

- Accessibility was renamed Device Control and Data Access ([TidBITS][tidbits]). **Reported.**
- Apps can no longer read the local permission database directly ([release notes][rn27]). **Confirmed.**
- A notification appears the first time an app keeps running after the user quits it, and the Dock shows that it is still running ([Apple][bgapp]). **Confirmed.**

**27.3**, from Apple's [release notes][rn273], [developer news][news], [support article][support], and [enterprise notes][enterprise]. All **confirmed**:

- Device Control and Data Access was split into System & App Protection Override and a new Accessibility setting.
- The new Accessibility setting is for assistive technology, and needs an Apple entitlement. Buffy isn't assistive technology, so it belongs under the override.
- People add an app by choosing it from a list, then allow either chosen apps or the whole Mac.
- An indicator appears while an app uses the permission.
- Permissions granted before the update stay in effect. Apps Apple calls "known" keep the old flow, but Apple doesn't say which apps those are.

SteerMouse 5.8.3 says only that it "adapted privacy settings for macOS 27.3" ([release notes][steermouse]). The changes above are almost certainly why, but its developer hasn't said what they changed. **Inferred.**

The change is new enough that details may move again. Apple said more about the entitlements would follow, and the 27.4 release notes had nothing on this subject when checked.

## What keeps a permission through an update

macOS records an app's **designated requirement** when the user grants access, then checks that each later version satisfies it ([TN3127][tn3127]). **Confirmed.**

| Signing | Designated requirement | After an update |
|---|---|---|
| Ad hoc | The hash of that exact build | Permission lost. Confirmed by [TN3127][tn3127]. |
| Self-signed | Bundle identifier plus the certificate's hash | Kept while the same certificate is used. Confirmed from [Apple's signing source][drmaker], and [reported working on macOS 27][dove]. |
| Apple Development | Bundle identifier plus the name on the certificate | Kept while that name stays the same. Confirmed by [TN3127][tn3127]. |
| Developer ID | Bundle identifier plus the Team ID | Kept. Confirmed by [TN3127][tn3127]. It should also survive renewing the certificate in the same team, which is inferred. |

As a local check, two small programs with the same identifier but different code were signed ad hoc. `codesign -d -r-` gave each a different `cdhash` requirement.

Other consequences:

- Changing from one kind of signing to another means granting access again, because the requirement changes. TN3127 gives Apple Development to Developer ID as an example. Choose before either Mac is set up.
- After a mismatch, System Settings can show the permission as on while macOS refuses it ([report on 27.3][nightjar]). Removing the app from the list and adding it again fixes it. **Reported.**
- Each executable with its own identity needs its own grant. Mac Mouse Fix users must approve its helper, not the main app ([report][mmf2122]). One executable is simpler.
- Before replacing a build, `codesign --verify -R` can check it against the installed version's requirement. This needs no permission.

## Developer ID, self-signed, or ad hoc

| | Developer ID, notarised | Self-signed | Ad hoc |
|---|---|---|---|
| Cost | [99 USD a year][enrol] | None | None |
| Permission survives updates | Yes | Yes, with the same certificate | No |
| Opening a downloaded copy | Normal first-open confirmation | Blocked until the user chooses [Open Anyway][gatekeeper] | Same as self-signed |
| Setup | Certificate, [Hardened Runtime, secure timestamp, and notarisation][notarise] | Create the certificate once and back up its private key | None |
| Main risk | Membership lapses, so [new updates can't be signed once the certificate expires][certs] | Losing the key means granting access again on both Macs | A new grant after every build |

Developer ID gives the least trouble, but nothing Buffy needs from macOS strictly requires it:

- Event taps and the override grant aren't tied to a kind of certificate in any Apple document found. AltTab's contributors use [a self-signed certificate][at-selfsigned] for this purpose. A Mac Mouse Fix contributor granted the override on 27.3 to builds [signed with a local certificate][mmf2147], without saying which kind. **Reported.**
- `SMAppService` needs a signed app, and notarisation is required only for apps that contain LaunchDaemons. **Confirmed** by `ServiceManagement/SMAppService.h`. One project reports a [self-signed login item working][snoozy]. A self-signed LaunchAgent is **untested**.

Gatekeeper's checks apply to [downloaded software][gatekeeper-security]. An app built on the Mac that runs it, or copied without the quarantine mark, should open without the block. AirDrop does add the mark ([Apple][notarise]). **Inferred** for Buffy.

## Opening at login and restarting after a crash

| Approach | Opens at login | Restarts after a crash |
|---|---|---|
| `SMAppService.mainApp` | Yes | No restart is documented |
| `SMAppService.loginItem`, a helper app in the bundle | Yes | Yes, after a crash or non-zero exit |
| `SMAppService.agent`, a LaunchAgent in the bundle | Yes | Yes, if `KeepAlive` says so |

**Confirmed** by Apple's [`register()` documentation][register] and `launchd.plist(5)`.

Use the agent, with:

- `BundleProgram` pointing at Buffy's main executable, so there is one executable and one grant. AltTab runs [its main executable from a LaunchAgent][at-login], although it installs the file itself instead of using `SMAppService`.
- `RunAtLoad` set to true.
- `KeepAlive` set to `{ SuccessfulExit: false }`. Buffy then returns after a crash, but stays closed when the user quits and it exits with status 0.
- `ProcessType` set to `Interactive`. Without it, launchd applies light CPU and I/O limits (`launchd.plist(5)`). Both [AltTab][at-login] and [Mac Mouse Fix][mmf-plist] set it.

Things to handle:

- launchd starts a job at most once every 10 seconds by default, so a crash can leave the mouse without Buffy for up to about that long. **Confirmed** by `launchd.plist(5)`.
- A missing permission must not cause an exit with an error, or launchd will keep restarting Buffy. It should stay open, say what is wrong, and wait.
- When an update changes an agent's executable, the app must register the agent again or it may not launch. Apple recommends unregistering first. **Confirmed** by `SMAppService.h`. Unregistering also stops the running agent.
- The user can turn the background item off in System Settings. `status` then returns `requiresApproval`, and `openSystemSettingsLoginItems()` opens the right page. **Confirmed** by `SMAppService.h`.
- Opening Buffy from Finder while launchd is already running it could start a second copy. **Untested.**
- At login, macOS can briefly report a permission as denied when it is granted ([AltTab report on 27.2.1][at6116]). Buffy should retry before showing a warning. **Reported.**

## Installing updates

| | By hand | Homebrew tap | Sparkle |
|---|---|---|---|
| What it needs | A copy of the build on each Mac | A cask, a download for every release, and [trust in the tap][taptrust] on each Mac | The framework, an update feed, an [EdDSA key][sparkle], and a download for every release |
| Gatekeeper | Depends how the copy arrives | [Homebrew marks cask downloads][brewsec] for checking, so an app that isn't notarised is blocked | Sparkle [removes the mark][sparkle-quarantine] after its own checks |
| Developer ID | Optional | Needed in practice | [Recommended, not required][sparkle] |
| Work per update | Quit, replace, and reopen on each Mac | `brew upgrade` on each Mac | Accept the update in Buffy |

None of the three affects whether the permission survives. Only the signature does.

A Homebrew formula that builds from source would sign ad hoc unless it did something extra, so it would lose the permission. **Inferred.**

For v1, use a small install script that checks the new build's signature, tells Buffy to unregister its agent, replaces the app in `/Applications`, and opens it. Buffy registers the agent again when it starts. Sparkle becomes worthwhile only if updates turn out to be frequent, or a nuisance on the second Mac.

## What the user sees

1. **First open.** With Developer ID, a confirmation that the app was downloaded. With a self-signed download, a block, then System Settings → Privacy & Security → Open Anyway and a password ([Apple][gatekeeper]).
2. **Main permission.** Buffy explains why it needs access, then opens System Settings. In System & App Protection Override, the user clicks **+**, picks Buffy, and chooses **Override System Protections**, not Choose Apps. They click OK in five sections, click **Allow System & App Protection Override**, and authenticate ([Apple][support], [Many Tricks' walkthrough][manytricks]).
   - The warning says Buffy could read, change, and delete all data, and monitor everything the user does. Apple shows this for every app of this kind, so Buffy should warn both users first.
   - Buffy then probably has to restart. LinearMouse [does this automatically][lm1573].
3. **Input Monitoring, if needed.** A separate entry in Privacy & Security, turned on for Buffy.
4. **Login item.** Buffy appears in General → Login Items & Extensions, where it can be turned off ([Apple][login]). macOS may show a notification that a background item was added (**reported**).
5. **Every day.** The menu bar shows an indicator for apps using the override. It can be reduced for each app with its **Live Activity** switch, but a plain icon remains ([Daring Fireball][df]). If SteerMouse and Middle use the same permission, the indicator is probably there already.
6. **After an update.** Nothing, if the signature matches. Otherwise step 2 again, starting by removing the old entry.

## Untested

In the order they matter:

1. Whether reading the MX Master 4 through its receiver needs Input Monitoring on 27.3.
2. Whether a self-signed Buffy keeps both permissions through an update on 27.3. The nearest report is from macOS 27, without a point release.
3. Whether a Blood executable can be signed with the Hardened Runtime, and notarised, without extra entitlements.
4. Whether a self-signed app can register a LaunchAgent that runs its main executable, restarts after a crash, and still has the permission.
5. What happens when Buffy is opened from Finder while launchd is running it.
6. What happens to clicks and scrolling when the permission is removed while an active tap is running.
7. Whether a copied, self-signed build opens on the second Mac without a Gatekeeper block.

Nothing here was tried with a real permission: no prompt was triggered, no setting changed, and no login item registered.

## Notes on sources

Apple's developer forums refused automated reading, apart from one thread. Only search excerpts were available for the answers attributed to Quinn "The Eskimo!" and other posters in [thread 857997][f857997], [thread 858535][f858535], and [thread 707680][f707680]. They say that sending events and active taps use a privilege called PostEvent, that listening uses ListenEvent, and that PostEvent is separate from Accessibility although System Settings lists them together. Read the threads before relying on details beyond that. Nothing above depends on them alone.

[at-fresh]: https://github.com/lwouis/alt-tab-macos/blob/88e404ca37221a95e5f673a865eed5a96dd0df40/src/macos/SystemPermissions.swift#L151-L167
[at-latency]: https://github.com/lwouis/alt-tab-macos/blob/88e404ca37221a95e5f673a865eed5a96dd0df40/src/events/TrackpadEvents.swift#L11-L24
[at-login]: https://github.com/lwouis/alt-tab-macos/blob/88e404ca37221a95e5f673a865eed5a96dd0df40/src/macos/LoginItem.swift#L10-L24
[at-perm]: https://github.com/lwouis/alt-tab-macos/blob/88e404ca37221a95e5f673a865eed5a96dd0df40/src/macos/SystemPermissions.swift
[at-request]: https://github.com/lwouis/alt-tab-macos/blob/88e404ca37221a95e5f673a865eed5a96dd0df40/src/macos/SystemPermissions.swift#L226-L239
[at-selfsigned]: https://github.com/lwouis/alt-tab-macos/blob/88e404ca37221a95e5f673a865eed5a96dd0df40/docs/contributing.md#L11
[at-taps]: https://github.com/lwouis/alt-tab-macos/blob/88e404ca37221a95e5f673a865eed5a96dd0df40/src/events/TrackpadEvents.swift#L78-L102
[at-touches]: https://github.com/lwouis/alt-tab-macos/blob/88e404ca37221a95e5f673a865eed5a96dd0df40/src/events/TrackpadEvents.swift#L142-L156
[at6116]: https://github.com/lwouis/alt-tab-macos/issues/6116
[bgapp]: https://support.apple.com/en-us/125671
[brewsec]: https://docs.brew.sh/Homebrew-Security-and-Supply-Chain#casks-have-a-different-trust-model
[certs]: https://developer.apple.com/support/certificates/
[df]: https://daringfireball.net/2026/12/macos_27-3_live_activity_protection_override
[dove]: https://github.com/doveide/dove/pull/220
[drmaker]: https://github.com/apple-oss-distributions/Security/blob/db15acbe6a7f257a859ad9a3bb86097bfe0679d9/OSX/libsecurity_codesigning/lib/drmaker.cpp#L62-L118
[enrol]: https://developer.apple.com/support/enrollment/
[enterprise]: https://support.apple.com/en-us/148830
[f122492]: https://developer.apple.com/forums/thread/122492
[f707680]: https://developer.apple.com/forums/thread/707680
[f857997]: https://developer.apple.com/forums/thread/857997
[f858535]: https://developer.apple.com/forums/thread/858535
[gatekeeper]: https://support.apple.com/en-us/102445
[gatekeeper-security]: https://support.apple.com/guide/security/gatekeeper-and-runtime-protection-sec5599b66df/web
[iohid]: https://github.com/apple-oss-distributions/IOKitUser/blob/323ead896d04424f87184d8f6ff0cce811aab106/hidsystem.subproj/IOHIDLib.h#L155-L160
[lm-health]: https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/LinearMouse/EventTap/EventTap.swift#L123-L144
[lm-settings]: https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/LinearMouse/AccessibilityPermission.swift#L102-L107
[lm-watchdog]: https://github.com/linearmouse/linearmouse/blob/ea144ebd05ef467a9f02af2870c97c12af71f2f2/LinearMouse/EventTap/GlobalEventTapWatchdog.swift#L65-L85
[lm1562]: https://github.com/linearmouse/linearmouse/issues/1562
[lm1572]: https://github.com/linearmouse/linearmouse/pull/1572
[lm1573]: https://github.com/linearmouse/linearmouse/pull/1573
[login]: https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac
[manytricks]: https://manytricks.com/blog/?p=6769
[mc-tap]: https://github.com/artginzburg/MiddleClick/blob/46a7fe7ebaca9cf8e5998f92d46706d03807f8ae/MiddleClick/Helpers/CGEventController.swift#L24-L36
[mmf-plist]: https://github.com/noah-nuebling/mac-mouse-fix/blob/0b0882d8f4fdb1d967f220d4a6b76b44204f79ca/Shared/HelperServices/sm_launchd.plist
[mmf2122]: https://github.com/noah-nuebling/mac-mouse-fix/issues/2122
[mmf2140]: https://github.com/noah-nuebling/mac-mouse-fix/issues/2140
[mmf2147]: https://github.com/noah-nuebling/mac-mouse-fix/pull/2147
[moom-faq]: https://manytricks.com/osticket/kb/faq.php?id=112
[news]: https://developer.apple.com/news/?id=oqng0zjk
[nightjar]: https://github.com/RamazanKara/nightjar/issues/508
[notarise]: https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution
[preflight]: https://developer.apple.com/documentation/coregraphics/cgpreflightlisteneventaccess()
[register]: https://developer.apple.com/documentation/servicemanagement/smappservice/register()
[rn27]: https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes
[rn273]: https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes
[snoozy]: https://github.com/ianbleaker/snoozy-scribe/pull/92
[sparkle]: https://sparkle-project.org/documentation/
[sparkle-quarantine]: https://github.com/sparkle-project/Sparkle/blob/515bfaa960e8c406c6967886eaaf6ac7da7d85fe/Autoupdate/SUPlainInstaller.m#L50-L55
[steermouse]: https://plentycom.jp/en/steermouse/download.php
[support]: https://support.apple.com/en-us/149699
[tap-timeout]: https://developer.apple.com/documentation/coregraphics/cgeventtype/tapdisabledbytimeout
[tapcreate]: https://developer.apple.com/documentation/coregraphics/cgevent/tapcreate(tap:place:options:eventsofinterest:callback:userinfo:)
[taptrust]: https://docs.brew.sh/Tap-Trust
[tidbits]: https://tidbits.com/2026/12/08/macos-27-3-makes-powerful-app-permissions-scarier-and-more-confusing/
[tn3127]: https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements
[wwdc]: https://developer.apple.com/videos/play/wwdc2019/701/
