# PROTOTYPE: the settings window in Blood

Throwaway code for [Prototype the settings window](https://github.com/brzzdev/SimpleScroll/issues/19), which holds the answer: layout A, built in Swift. The app was still called Buffy when this was written.

`./run.sh` builds the app and starts it with nothing shown. Opening it again shows the window and a Dock icon. A panel under the window switches between three layouts:

- **A, Table:** every Binding at once, "Alone" beside "With ⌘ Held".
- **B, Sidebar:** Inputs down the side with a summary each, and one Input's choices beside them.
- **C, Layers:** one choice per Input. Holding ⌘ shows the ⌘ choices.

Nothing is saved, no real Input changes, and the cursor speed slider does nothing.

- `src/bindings.blood` is the model, with no AppKit in it.
- `src/kit.blood` declares AppKit and the Objective-C runtime.
- `src/window.blood` holds the layouts.
- `src/main.blood` handles launching, closing, clicks, and recording.
