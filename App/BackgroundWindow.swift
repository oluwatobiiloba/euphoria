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
    @AppStorage("backgroundAsksForTable") private var asksForTable = false
    /// The table while the picture is being dragged or sized. The wallpaper follows once that is done.
    @State private var moving: PictureTable?
    @State private var beforeDrag: PictureTable?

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
        return [.text(idea)] + (asksForTable ? [.text("An empty tabletop in the foreground, seen from the front")] : [])
    }

    /// The table in the picture, if the player on show stands on it.
    private var table: PictureTable? {
        guard model.usesOwnPicture, model.look.player.canChangeTables else { return nil }
        return moving ?? model.look.pictureTable
    }

    private var shown: SharedState {
        var state = model.state
        if let moving { state.look.pictureTable = moving }
        return state
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            GeometryReader { place in
                ScenePreview(state: shown).overlay {
                    if table != nil { // above the preview, which would keep the mouse to itself
                        Color.clear
                            .contentShape(.rect)
                            .gesture(drag(on: place.size))
                            .pointerStyle(moving == nil ? .grabIdle : .grabActive)
                    }
                }
            }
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
            if model.usesOwnPicture { tableChoice }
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
                        Toggle("Ask for a table in the picture", isOn: $asksForTable).disabled(concepts.isEmpty)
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

    @ViewBuilder private var tableChoice: some View {
        if model.look.player.canChangeTables {
            VStack(alignment: .leading, spacing: 8) {
                Picker("The player stands on", selection: $model.usesPictureTable) {
                    Text("Its own table").tag(false)
                    Text("The table in your picture").tag(true)
                }
                .pickerStyle(.radioGroup)
                if let table {
                    Slider(value: Binding { table.zoom } set: { moving = table.zoomed(to: $0) }, in: PictureTable.zooms) { Text("Picture size") } onEditingChanged: { if !$0 { finishMoving() } }
                    Text("Drag the picture until its table is under the player.").font(.callout).foregroundStyle(.secondary)
                } else if model.foundNoTable {
                    HStack {
                        Text("No table was found in this picture, so the player keeps its own.").font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("Place It by Hand") { model.setPictureTable(.usual) }
                    }
                }
            }
        } else {
            Text("The \(model.look.player.name) keeps its mantelpiece and the fire under it.").font(.callout).foregroundStyle(.secondary)
        }
    }

    private func drag(on screen: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { drag in
                guard let start = beforeDrag ?? table, let picture = model.look.background.flatMap({ Backdrop.size(of: $0) }) else { return }
                beforeDrag = start
                moving = start.moved(by: drag.translation, on: screen, picture: picture, player: model.look.player)
            }
            .onEnded { _ in finishMoving() }
    }

    private func finishMoving() {
        if let moving { model.setPictureTable(moving) }
        moving = nil
        beforeDrag = nil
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
                if state.look != oldValue.look, !follow(from: oldValue.look) {
                    scene?.root.removeFromSuperlayer()
                    scene = nil
                }
                if state.playback != oldValue.playback { artwork = nil }
                needsLayout = true
            }
        }

        private var scene: PlayerScene?
        private var artwork: CGImage?
        private var levels = Levels()
        private var sound = SoundSource()
        private var timer: Timer?

        /// While the picture is being moved, the scene doesn't have to be built again.
        private func follow(from old: Look) -> Bool {
            var same = old
            same.pictureTable = state.look.pictureTable
            guard same == state.look, let table = state.look.pictureTable, let scene else { return false }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            return scene.move(to: table)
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
                scene = PlayerScene(look: state.look, size: bounds.size, scale: window?.backingScaleFactor ?? 2)
                if let scene { layer.addSublayer(scene.root) }
            }
            let picture = artwork ?? Artwork.image(for: state.playback)
            artwork = picture
            levels.follow(sound.sound(for: state))
            scene?.show(Moment(state.playback, levels: levels, artwork: picture))
            CATransaction.commit()
        }
    }
}
