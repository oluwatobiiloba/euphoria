import EuphoriaKit
import ImagePlayground
import SwiftUI

/// Where people choose what is behind the player.
struct BackgroundWindow: View {
    @Bindable var model: AppModel
    @Environment(\.supportsImagePlayground) private var canCreate
    @State private var isCreating = false
    @State private var isChoosing = false
    @State private var problem: String?

    @AppStorage("backgroundIdea") private var idea = ""
    @AppStorage("backgroundHasTable") private var hasTable = true

    private static let ideas = [
        "A veranda after the rain, with palm trees and red earth",
        "A beach at dusk with painted fishing boats",
        "A busy market street with stacks of wax-print cloth",
        "The savannah at golden hour with acacia trees",
        "A city at night seen from a high balcony",
        "A cosy living room with lace curtains and family photos",
    ]

    private static var whereCreated: String {
        if #available(macOS 27, *) { "Image Playground creates pictures on Apple's Private Cloud Compute servers, so what you describe is sent there." }
        else { "Image Playground creates pictures on this Mac. If you pick a ChatGPT style, what you describe is sent to OpenAI." }
    }

    /// Image Playground starts on these as soon as it opens, before anyone can change them, so they are only
    /// ever what the person asked for. With none, it opens empty and shows its own suggestions.
    private var concepts: [ImagePlaygroundConcept] {
        let idea = idea.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !idea.isEmpty else { return [] }
        return [.text(idea)] + (hasTable ? [.text("An empty tabletop in the foreground, seen from the front")] : [])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ScenePreview(state: model.state)
                .aspectRatio(1.52, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 10))
                .accessibilityLabel("Preview of the wallpaper")
            Picker("Background", selection: $model.usesOwnPicture) {
                Text("The Player's Room").tag(false)
                Text("Your Picture").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(model.ownPicture == nil)
            GroupBox("Create one with Image Playground") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top) {
                        TextField("Describe a place, or leave this empty to start in Image Playground", text: $idea, axis: .vertical)
                            .lineLimit(2...4)
                            .textFieldStyle(.roundedBorder)
                        Menu("Ideas") { ForEach(Self.ideas, id: \.self) { idea in Button(idea) { self.idea = idea } } }
                            .fixedSize()
                    }
                    HStack {
                        Toggle("Add a table for the player to stand on", isOn: $hasTable).disabled(concepts.isEmpty)
                        Spacer()
                        Button(concepts.isEmpty ? "Open Image Playground…" : "Create…") { isCreating = true }.buttonStyle(.borderedProminent)
                    }
                }
                .padding(6)
            }
            .disabled(!canCreate)
            Button("Choose a Picture…", systemImage: "photo") { isChoosing = true }
            Text(canCreate ? Self.whereCreated + " Pictures you choose yourself stay on this Mac."
                : "Image Playground needs Apple Intelligence, which is off or not available on this Mac. You can still choose a picture.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 560)
        .imagePlaygroundSheet(isPresented: $isCreating, concepts: concepts, onCompletion: use)
        .screenShapedImagePlayground()
        .ordinaryAppWhileOpen()
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.image]) { result in
            switch result {
            case .success(let picture):
                let isOpen = picture.startAccessingSecurityScopedResource()
                use(picture)
                if isOpen { picture.stopAccessingSecurityScopedResource() }
            case .failure(let error): problem = error.localizedDescription
            }
        }
        .alert("That picture can't be used", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {} message: { Text(problem ?? "") }
    }

    private func use(_ picture: URL) {
        do { try model.setOwnPicture(picture) } catch { problem = error.localizedDescription }
    }
}

private extension View {
    /// Asks Image Playground for a picture shaped like the screen. Before macOS 27 it can't be asked, and the
    /// wallpaper crops what it makes.
    @ViewBuilder func screenShapedImagePlayground() -> some View {
        if #available(macOS 27, *) {
            var options = ImagePlaygroundOptions()
            let _ = options.sizeSpecification = .closest(to: NSScreen.main?.frame.size ?? CGSize(width: 1600, height: 1000))
            imagePlaygroundOptions(options)
        } else {
            self
        }
    }
}

/// The wallpaper as it looks now, moving with the music.
struct ScenePreview: NSViewRepresentable {
    let state: SharedState

    func makeNSView(context: Context) -> SceneView { SceneView() }
    func updateNSView(_ view: SceneView, context: Context) { view.state = state }

    final class SceneView: NSView {
        var state = SharedState() {
            didSet {
                if state.look != oldValue.look { scene = nil }
                if state.playback != oldValue.playback { artwork = nil }
                needsLayout = true
            }
        }

        private var scene: PlayerScene?
        private var artwork: CGImage?
        private var levels = Levels()
        private var timer: Timer?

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
                scene = PlayerScene(look: state.look, size: bounds.size, scale: window?.backingScaleFactor ?? 2)
                if let scene { layer.addSublayer(scene.root) }
            }
            let picture = artwork ?? Artwork.image(for: state.playback)
            artwork = picture
            levels.follow(state.playback.isPlaying ? Levels.simulated(at: state.playback.position(at: .now)) : Levels.silence)
            scene?.show(Moment(state.playback, levels: levels, artwork: picture))
            CATransaction.commit()
        }
    }
}
