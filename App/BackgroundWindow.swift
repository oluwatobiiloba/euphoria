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
    /// The player's place while it is being dragged or sized. The wallpaper follows once that is done.
    @State private var moving: Spot?
    @State private var beforeDrag: Spot?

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

    /// Where the player on show stands in the picture, if it does.
    private var spot: Spot? { moving ?? model.look.spot }

    private var shown: SharedState {
        var state = model.state
        let player = state.look.player
        if let moving { state.look.stand?[player] = moving }
        return state
    }

    private var isChoosingPlace: Bool { if case .choosing = model.placing, model.usesOwnPicture, model.look.player.canChangeTables { true } else { false } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            GeometryReader { place in
                if isChoosingPlace, let name = model.look.background {
                    PlacePicker(name: name, furniture: model.furniture, choose: model.stand)
                } else {
                    ScenePreview(state: shown, isMoving: moving != nil).overlay {
                        if spot != nil { // above the preview, which would keep the mouse to itself
                            Color.clear
                                .contentShape(.rect)
                                .gesture(drag(on: place.size))
                                .pointerStyle(moving == nil ? .grabIdle : .grabActive)
                        }
                    }
                }
            }
            .aspectRatio(1.52, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 10))
            .accessibilityLabel(isChoosingPlace ? "Your picture" : "Preview of the wallpaper")
            Picker("Background", selection: $model.usesOwnPicture) {
                Text("The Player's Room").tag(false)
                Text("Your Picture").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(model.ownPicture == nil)
            if model.usesOwnPicture {
                if model.look.player.canChangeRoom { placeChoice } else { Text("The \(model.look.player.name) keeps its own room. Your picture is behind the other players.").foregroundStyle(.secondary) }
            }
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
        .onDisappear { model.finishPlacing() }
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

    @ViewBuilder private var placeChoice: some View {
        let player = model.look.player
        if player.canChangeTables {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .lastTextBaseline) {
                    Picker("The player stands on", selection: $model.standsInPicture) {
                        Text("Its own table").tag(false)
                        Text("Furniture in your picture").tag(true)
                    }
                    .pickerStyle(.radioGroup)
                    .fixedSize()
                    ExperimentalTag()
                }
                Group {
                    switch model.placing {
                    case .fetching: working("macOS is getting what it needs to recognise furniture. This happens once.")
                    case .looking: working("Looking for a place for the \(player.name)…")
                    case .choosing(let isUnsure):
                        HStack {
                            Text(request(for: player, isUnsure: isUnsure))
                            Spacer()
                            if model.look.stand != nil { Button("Cancel") { model.stopChoosing() } }
                        }
                    case nil:
                        if let spot {
                            Slider(value: Binding { spot.size } set: { moving = spot.resized(to: $0, player: player) }, in: Spot.sizes) { Text("Player size") } onEditingChanged: { if !$0 { finishMoving() } }
                                .foregroundStyle(.primary)
                                .font(.body)
                            chooseAgain("Drag the player to move it.")
                        } else if model.look.stand != nil {
                            chooseAgain("There is no room for the \(player.name) there, so it keeps its own table. You can choose another place for it, such as the floor.")
                        }
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text("The \(player.name) keeps its mantelpiece and the fire under it.").font(.callout).foregroundStyle(.secondary)
        }
    }

    private func request(for player: Player, isUnsure: Bool) -> String {
        guard #available(macOS 27, *) else { return "Click the spot where the \(player.name) should stand." }
        return (isUnsure ? "Euphoria isn't sure what it can stand on. " : "") + "Click the table, shelf or cabinet for the \(player.name)."
    }

    private func chooseAgain(_ text: String) -> some View {
        HStack {
            Text(text)
            Spacer()
            Button("Choose Another Place…") { model.choosePlace() }.fixedSize()
        }
    }

    private func working(_ text: String) -> some View {
        HStack {
            ProgressView().controlSize(.small)
            Text(text)
        }
    }

    private func drag(on screen: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { drag in
                guard let start = beforeDrag ?? spot else { return }
                beforeDrag = start
                moving = start.moved(by: drag.translation, on: screen, player: model.look.player)
            }
            .onEnded { _ in finishMoving() }
    }

    private func finishMoving() {
        if let moving { model.set(moving) }
        moving = nil
        beforeDrag = nil
    }

    private func use(_ picture: URL) {
        do { try model.setOwnPicture(picture) } catch { problem = error.localizedDescription }
    }
}

/// Marks something that doesn't always work yet.
private struct ExperimentalTag: View {
    var body: some View {
        Text("Experimental")
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .foregroundStyle(.tint)
            .background(.tint.opacity(0.15), in: .capsule)
            .help("This is new and still being improved. It may not suit every picture.")
    }
}

/// All of the person's picture, to click a place in. The furniture that was found is lighter.
private struct PlacePicker: View {
    let name: String
    let furniture: [FurnitureFinder.Find]
    let choose: (CGPoint) -> Void
    @State private var picture: CGImage?

    var body: some View {
        ZStack {
            Color.black
            if let picture {
                Image(decorative: picture, scale: 1)
                    .resizable()
                    .overlay {
                        ForEach(furniture.indices, id: \.self) { index in
                            if let outline = furniture[index].outline.picture { Image(decorative: outline, scale: 1).resizable().opacity(0.25) }
                        }
                    }
                    .overlay {
                        GeometryReader { place in
                            Color.clear
                                .contentShape(.rect)
                                .onTapGesture { choose(CGPoint(x: $0.x / place.size.width, y: $0.y / place.size.height)) }
                        }
                    }
                    .aspectRatio(CGSize(width: picture.width, height: picture.height), contentMode: .fit)
                    .pointerStyle(.rectSelection)
            }
        }
        .accessibilityElement()
        .accessibilityActions {
            ForEach(furniture.indices, id: \.self) { index in Button("Use the \(furniture[index].name)") { choose(furniture[index].furniture?.middle ?? furniture[index].outline.middle) } }
        }
        .task(id: name) { picture = Backdrop.picture(named: name) }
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
    /// Whether the player is being moved. It is drawn sharp again after that.
    var isMoving = false

    func makeNSView(context: Context) -> SceneView { SceneView() }
    func updateNSView(_ view: SceneView, context: Context) {
        view.isMoving = isMoving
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
                scene = PlayerScene(look: state.look, size: bounds.size, scale: window?.backingScaleFactor ?? 2)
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
