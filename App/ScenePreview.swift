import AppKit
import EuphoriaKit
import SwiftUI

/// The wallpaper as it looks now, moving with the music.
struct ScenePreview: NSViewRepresentable {
    let state: SharedState
    /// Whether the player is being moved. It is drawn sharp again after that.
    var isMoving = false
    /// A scene that is being made, to show in place of the player's.
    var making: SceneSource?

    func makeNSView(context: Context) -> SceneView { SceneView() }
    func updateNSView(_ view: SceneView, context: Context) {
        view.isMoving = isMoving
        view.making = making
        view.state = state
    }

    final class SceneView: NSView {
        var state = SharedState() {
            didSet {
                if state.look != oldValue.look, !follow(from: oldValue.look) { startAgain() }
                if state.playback != oldValue.playback { artwork = nil }
                needsLayout = true
            }
        }

        private var scene: PlayerScene?
        private var artwork: CGImage?
        private var levels = Levels()
        private var sound = SoundSource()
        private var timer: Timer?

        var making: SceneSource? {
            didSet { if making != oldValue { startAgain() } }
        }

        var isMoving = false {
            didSet { if oldValue, !isMoving { startAgain() } }
        }

        private func startAgain() {
            scene?.root.removeFromSuperlayer()
            scene = nil
            needsLayout = true
        }

        /// While the player is being moved, the scene doesn't have to be built again.
        private func follow(from old: Look) -> Bool {
            var same = old
            same.stand = state.look.stand
            guard isMoving, same == state.look, let spot = state.look.spot, let scene else { return false }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            return scene.move(to: spot)
        }

        override func viewDidMoveToWindow() {
            wantsLayer = true
            timer?.invalidate()
            guard window != nil else { return }
            timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.draw() } }
        }

        override func layout() {
            super.layout()
            draw()
        }

        private func draw() {
            guard let layer, bounds.width > 0, window?.occlusionState.contains(.visible) == true else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if scene?.root.bounds.size != bounds.size {
                scene?.root.removeFromSuperlayer()
                scene = PlayerScene(look: state.look, size: bounds.size, scale: window?.backingScaleFactor ?? 2, source: making)
                if let scene { layer.addSublayer(scene.root) }
            }
            let picture = artwork ?? Artwork.image(for: state.playback)
            artwork = picture
            levels.follow(sound.sound(for: state))
            scene?.show(Moment(state, levels: levels, artwork: picture))
            CATransaction.commit()
        }
    }
}
