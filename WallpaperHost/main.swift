import AppKit

// Holds the wallpaper extension and does nothing else. macOS registers an app's extensions again every time the
// app opens, which stops a wallpaper that is showing. So the wallpaper can't live in Euphoria.app itself, which
// people open and quit. Euphoria opens this one once, so that macOS learns about the wallpaper.
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
DispatchQueue.main.async { app.terminate(nil) }
app.run()
