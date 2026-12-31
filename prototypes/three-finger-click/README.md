# PROTOTYPE: Three-Finger Click in Blood beside a Swift twin

Throwaway code for [issue 7](https://github.com/brzzdev/Buffy/issues/7): does a Three-Finger Click built in Blood behave as well as the same thing in Swift?

- `blood/` and `swift/` hold the twins. Each counts fingers with a listen-only gesture tap and rewrites the click in an active tap.
- `range/` is a test app that runs one twin at a time and logs to `~/Library/Logs/BuffyPrototype`. The twins use its permission.

`./run.sh install` builds the app, puts it in `/Applications`, and opens it. Set `SIGN_IDENTITY` to a code-signing identity so the permission survives a rebuild.

`"Buffy Prototype" --bench 400 3` posts synthetic clicks with the finger count pinned at three. It takes over the pointer for about a minute, so run it in a VM.
