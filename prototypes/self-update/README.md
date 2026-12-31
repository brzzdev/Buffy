# PROTOTYPE: a Swift app that updates itself and keeps its permission

Throwaway code for [issue 18](https://github.com/brzzdev/SimpleScroll/issues/18): can a notarised Swift app update itself with Sparkle, come back through its login agent, and keep its permission?

- `main.swift` is the app. Opened normally, it registers its LaunchAgent and exits. Run by the agent, it turns button 6 into a Middle Click and updates itself. It logs to `~/Library/Logs/SimpleScrollPrototype.log`.
- `probe.swift` drives it from outside: `check` for updates, `click` button 6 and print what arrives, `list` the running copies, or `quit` them. It needs the permission too.
- `build.sh <version> [dmg]` builds and signs one version into `build/`. It needs `SIGN_IDENTITY`, `SPARKLE` (an unpacked Sparkle release, 2.11.2 here), and `SPARKLE_PUBLIC_KEY`.

To run it, notarise and staple version 1's DMG and version 2's app. Install version 1, then serve a zip of version 2 and an `appcast.xml` signed with `sign_update` on `http://localhost:8000`. Use a VM: the app needs System & App Protection Override for the whole Mac.
