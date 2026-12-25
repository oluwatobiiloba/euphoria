import AppKit
import EuphoriaKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// `project.yml` tells macOS about it, so that such a file opens in Euphoria.
    static let euphoriaScene = UTType(exportedAs: "com.novacaneapp.euphoria.scene", conformingTo: .data)
}

/// A scene that is being made. Its pictures are in a folder of their own, and nothing shows it until it is saved.
@MainActor @Observable
final class SceneDraft: Identifiable {
    private(set) var file: SceneFile
    /// The piece that is chosen.
    var piece: Int?
    var light = Light.day
    /// Small copies of its pictures, to draw with. Day is always there.
    private(set) var photographs: [Light: CGImage] = [:]
    private(set) var isChanged = false
    let isNew: Bool

    @ObservationIgnored let folder: URL
    @ObservationIgnored var undo: UndoManager?
    /// What was changed last, so that a colour that is being looked for is one step to undo, and not a hundred.
    @ObservationIgnored private var lastChange: String?

    var source: SceneSource { SceneSource(making: file, in: folder, photograph: photographs[light] ?? photographs[.day]) }

    var name: String {
        get { file.name }
        set { change("name") { $0.name = String(newValue.filter { !$0.isNewline }.prefix(40)) } }
    }

    /// Why it can't be saved yet.
    var isMissing: String? {
        if name.trimmingCharacters(in: .whitespaces).isEmpty { return "Give the scene a name." }
        if !file.buttons.contains(where: { $0.does == .playPause }) { return "Add a play button to save the scene." }
        return file.check().first.map { "This can't be saved: \($0)." }
    }

    /// A new one, from someone's own picture.
    init(picture: URL) async throws {
        isNew = true
        folder = try Self.newFolder()
        // An id unlike any other, also on a friend's Mac.
        file = .beginning(id: SceneLibrary.ownPrefix + UUID().uuidString.lowercased().prefix(13), name: "My Scene")
        do { try await use(picture, for: .day) } catch {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: "That file isn't a picture Euphoria can use."])
        }
        isChanged = false
    }

    /// One that was made before, to go on with.
    init(changing player: Player) throws {
        isNew = false
        folder = try Self.newFolder()
        var copy = try ScenePack.copy(player, to: folder)
        copy.version = min(copy.version + 1, 100_000)
        file = copy
        for light in Light.allCases { photographs[light] = Self.small(folder, light) }
        guard photographs[.day] != nil else { throw ScenePack.Problem.damaged }
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private static func newFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "euphoria-making-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    // MARK: Pictures

    func use(_ picture: URL, for light: Light) async throws {
        try await Self.save(picture, light, folder)
        photographs[light] = Self.small(folder, light)
        isChanged = true
    }

    /// Goes back to showing the day's picture in this light.
    func removePicture(for light: Light) {
        guard light != .day else { return }
        try? FileManager.default.removeItem(at: Self.url(folder, light))
        photographs[light] = nil
        isChanged = true
    }

    private nonisolated static func url(_ folder: URL, _ light: Light) -> URL { folder.appending(path: "0-\(light.rawValue).heic") }

    @concurrent private static func save(_ picture: URL, _ light: Light, _ folder: URL) async throws {
        let isOpen = picture.startAccessingSecurityScopedResource()
        defer { if isOpen { picture.stopAccessingSecurityScopedResource() } }
        try ScenePack.savePhotograph(picture, light: light, in: folder)
    }

    private static func small(_ folder: URL, _ light: Light) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url(folder, light) as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 1664] as CFDictionary)
    }

    // MARK: Changing it

    /// Changes with the same name, one after another, are undone together.
    func change(_ name: String? = nil, _ change: (inout SceneFile) -> Void) {
        var new = file
        change(&new)
        guard new != file else { return }
        if name == nil || name != lastChange { remember(file) }
        lastChange = name
        file = new
        isChanged = true
    }

    /// The next change is a step of its own.
    func finishChange() { lastChange = nil }

    private func remember(_ old: SceneFile) {
        undo?.registerUndo(withTarget: self) { draft in
            MainActor.assumeIsolated {
                draft.remember(draft.file)
                draft.file = old
                draft.lastChange = nil
                if let piece = draft.piece, !old.pieces.contains(piece) { draft.piece = nil }
            }
        }
    }

    func add(_ addition: SceneFile.Addition) {
        var new: Int?
        change { new = $0.add(addition) }
        piece = new
    }

    func removePiece() {
        guard let piece else { return }
        change { $0.remove(piece) }
        self.piece = nil
    }

    /// Puts it with the other scenes, if it passes the same checks as any other.
    func save() async throws -> Player {
        var file = file
        file.name = file.name.trimmingCharacters(in: .whitespaces)
        return try await Self.add(file, folder)
    }

    @concurrent private static func add(_ file: SceneFile, _ folder: URL) async throws -> Player { try SceneLibrary.add(ScenePack.pack(file, in: folder), as: file.id) }
}

// MARK: - The sheet

/// Where people make a scene from a picture: they put parts on it, and see at once what it will look like.
struct SceneMaker: View {
    @Bindable var draft: SceneDraft
    let playback: PlaybackState
    let saved: (Player) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.undoManager) private var undo
    @State private var isChoosing = false
    @State private var isSaving = false
    @State private var isLeaving = false
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    SceneCanvas(draft: draft, playback: playback)
                        .aspectRatio(PictureSpace.bounds.size, contentMode: .fit)
                        .clipShape(.rect(cornerRadius: 10))
                    lights
                }
                .frame(width: 740)
                sidebar.frame(width: 230)
            }
            .padding(20)
            Divider()
            HStack(spacing: 12) {
                if let missing = draft.isMissing { Text(missing).foregroundStyle(.secondary).lineLimit(2) }
                Spacer()
                if isSaving { ProgressView().controlSize(.small) }
                Button("Cancel", role: .cancel) { if draft.isChanged { isLeaving = true } else { dismiss() } }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction).disabled(draft.isMissing != nil || isSaving)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .interactiveDismissDisabled()
        .onChange(of: undo, initial: true) { draft.undo = undo }
        .onDisappear { undo?.removeAllActions(withTarget: draft) }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.image]) { result in
            let light = draft.light
            Task { do { try await draft.use(result.get(), for: light) } catch { problem = "That file isn't a picture Euphoria can use." } }
        }
        .alert("That didn't work", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {} message: { Text(problem ?? "") }
        .confirmationDialog(draft.isNew ? "Throw this scene away?" : "Throw your changes away?", isPresented: $isLeaving) {
            Button(draft.isNew ? "Throw Away" : "Throw Changes Away", role: .destructive) { dismiss() }
            Button("Keep Working", role: .cancel) {}
        }
    }

    private func save() {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                saved(try await draft.save())
                dismiss()
            } catch { problem = error.localizedDescription }
        }
    }

    // MARK: The picture

    private var lights: some View {
        HStack(spacing: 12) {
            Picker("Light", selection: $draft.light) { ForEach(Light.allCases) { Text($0.name).tag($0) } }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            if draft.light == .day {
                Spacer()
                Button("Change the Picture…") { isChoosing = true }
            } else if draft.photographs[draft.light] == nil {
                Text("Shows the \(Light.day.name.lowercased()) picture.").foregroundStyle(.secondary)
                Spacer()
                Button("Choose One for \(draft.light.name)…") { isChoosing = true }
            } else {
                Spacer()
                Button("Use the \(Light.day.name) Picture") { draft.removePicture(for: draft.light) }
                Button("Change the Picture…") { isChoosing = true }
            }
        }
    }

    // MARK: What is on it

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Name", text: $draft.name, prompt: Text("Name of the scene")).textFieldStyle(.roundedBorder).labelsHidden().accessibilityLabel("Name of the scene")
            List(selection: $draft.piece) {
                ForEach(draft.file.pieces.reversed(), id: \.self) { Text(draft.file.name(of: $0)).tag($0) } // the one in front first
            }
            .listStyle(.bordered)
            .alternatingRowBackgrounds(.disabled)
            .onDeleteCommand { draft.removePiece() }
            .accessibilityLabel("Parts of the scene")
            Menu("Add") {
                ForEach([SceneFile.Addition.cover, .title, .artist, .time, .progress]) { add($0) }
                Divider()
                ForEach([SceneFile.Addition.meters, .light, .record, .spinner, .speaker]) { add($0) }
                Divider()
                ForEach([SceneFile.Addition.playPause, .previous, .next, .volume]) { add($0) }
            }
            Divider()
            if let piece = draft.piece { inspector(piece) } else {
                Text("Drag what is on the picture to move it, and drag its corner to make it larger or smaller.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func add(_ addition: SceneFile.Addition) -> some View { Button(addition.name) { draft.add(addition) }.help(addition.help) }

    @ViewBuilder private func inspector(_ piece: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(draft.file.name(of: piece)).font(.headline)
            if draft.file.colour(of: piece) != nil {
                ColorPicker("Colour", selection: Binding { Color(draft.file.colour(of: piece) ?? 0) } set: { colour in draft.change("colour \(piece)") { $0.paint(piece, colour.number) } }, supportsOpacity: false)
            }
            if draft.file.font(of: piece) != nil {
                Picker("Letters", selection: Binding { draft.file.font(of: piece) ?? .print } set: { font in draft.change { $0.setFont(piece, font) } }) {
                    ForEach(SceneFile.Drawing.Font.allCases, id: \.self) { Text($0.name).tag($0) }
                }
            }
            HStack {
                Button { draft.change { $0.resize(piece, by: 1 / 1.1) } } label: { Image(systemName: "minus").frame(width: 14, height: 14) }.keyboardShortcut("-").help("Smaller").accessibilityLabel("Smaller")
                Button { draft.change { $0.resize(piece, by: 1.1) } } label: { Image(systemName: "plus").frame(width: 14, height: 14) }.keyboardShortcut("+").help("Larger").accessibilityLabel("Larger")
                Spacer()
                Button("Remove", role: .destructive) { draft.removePiece() }
            }
        }
    }
}

private extension SceneFile.Drawing.Font {
    var name: String {
        switch self {
        case .display: "Display"
        case .handwriting: "Handwriting"
        case .print: "Regular"
        case .printBold: "Bold"
        }
    }
}

private extension Color {
    init(_ number: UInt32) { self.init(.sRGB, red: Double(number >> 16 & 255) / 255, green: Double(number >> 8 & 255) / 255, blue: Double(number & 255) / 255) }

    var number: UInt32 {
        guard let colour = NSColor(self).usingColorSpace(.sRGB) else { return 0xffffff }
        return [colour.redComponent, colour.greenComponent, colour.blueComponent].reduce(0) { $0 << 8 | UInt32((min(max($1, 0), 1) * 255).rounded()) }
    }
}

// MARK: - The canvas

/// The scene as it will be, moving with the music, and a frame round what is chosen.
struct SceneCanvas: View {
    let draft: SceneDraft
    let playback: PlaybackState

    private enum Hold { case piece(Int), corner(Int, CGPoint) }
    @State private var hold: Hold?
    /// The scene when the mouse went down. Every step starts from it, so that nothing drifts.
    @State private var before: SceneFile?
    @State private var hasMoved = false
    /// Whether this press of the mouse chose the piece it is on.
    @State private var isNewChoice = false
    @State private var pointed: Int?
    @State private var opened = Date.now
    @FocusState private var isFocused: Bool

    private static let corner: CGFloat = 16

    private var state: SharedState {
        // With nothing playing there would be little to see, so then it is a song of ours.
        let track = playback.title == PlaybackState.nothing.title && playback.duration == 0 ? PlaybackState(title: "Late Bus Home", artist: "Paper Lanterns", duration: 214, isPlaying: true, position: 30, measuredAt: opened, volume: 0.6) : playback
        return SharedState(playback: track, look: Look(player: Player(draft.file.id), finish: 0, light: draft.light))
    }

    var body: some View {
        GeometryReader { place in
            let size = place.size
            ScenePreview(state: state, making: draft.source)
                .overlay {
                    ZStack(alignment: .topLeading) {
                        Color.clear
                        if let pointed, pointed != draft.piece, hold == nil { outline(pointed, in: size).opacity(0.6) }
                        if let piece = draft.piece {
                            outline(piece, in: size)
                            let end = corner(of: piece, in: size)
                            Circle().fill(.white).stroke(Color.accentColor, lineWidth: 2).frame(width: 11, height: 11).position(end)
                        }
                    }
                    .contentShape(.rect)
                    .gesture(drag(in: size))
                    .onContinuousHover { hover in
                        if case .active(let point) = hover { pointed = pieces(at: point, in: size).first } else { pointed = nil }
                    }
                    .pointerStyle(pointer)
                }
                .focusable()
                .focused($isFocused)
                .focusEffectDisabled()
                .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], phases: [.down, .repeat]) { nudge($0) }
                .onDeleteCommand { draft.removePiece() }
                .onExitCommand(perform: draft.piece == nil ? nil : { draft.piece = nil })
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("The scene. Its parts are in the list next to it.")
        }
    }

    private var pointer: PointerStyle {
        switch hold {
        case .corner: .frameResize(position: .bottomTrailing)
        case .piece: .grabActive
        case nil: pointed == nil ? .default : .grabIdle
        }
    }

    private func outline(_ piece: Int, in size: CGSize) -> some View {
        let frame = place(of: piece, in: size)
        return RoundedRectangle(cornerRadius: 3)
            .strokeBorder(.white, lineWidth: 1.5)
            .shadow(color: .black.opacity(0.7), radius: 1.5) // shows on any picture
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
    }

    // MARK: Where things are

    private func place(of piece: Int, in size: CGSize) -> CGRect { PictureSpace.onScreen(draft.file.frame(of: piece), screen: size).insetBy(dx: -4, dy: -4) }

    private func corner(of piece: Int, in size: CGSize) -> CGPoint {
        let frame = place(of: piece, in: size)
        return CGPoint(x: frame.maxX, y: frame.maxY)
    }

    /// The pieces under the mouse, from the one in front.
    private func pieces(at point: CGPoint, in size: CGSize) -> [Int] { draft.file.pieces.reversed().filter { place(of: $0, in: size).contains(point) } }

    // MARK: The mouse and the keys

    private func drag(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                if before == nil { begin(at: drag.startLocation, in: size) }
                guard hasMoved || hypot(drag.translation.width, drag.translation.height) > 3, let before, let hold else { return }
                hasMoved = true
                let unit = PictureSpace.visibleRect(filling: size).width / size.width
                draft.change("drag") { file in
                    file = before
                    switch hold {
                    case .piece(let piece): file.move(piece, by: CGSize(width: drag.translation.width * unit, height: drag.translation.height * unit))
                    case .corner(let piece, let middle):
                        func reach(_ point: CGPoint) -> Double { hypot(point.x - middle.x, point.y - middle.y) }
                        file.resize(piece, by: reach(drag.location) / max(1, reach(drag.startLocation)))
                    }
                }
            }
            .onEnded { drag in
                if !hasMoved { click(at: drag.startLocation, in: size) }
                (hold, before, hasMoved) = (nil, nil, false)
                draft.finishChange()
            }
    }

    private func begin(at point: CGPoint, in size: CGSize) {
        isFocused = true
        draft.finishChange()
        (before, isNewChoice) = (draft.file, false)
        let here = pieces(at: point, in: size)
        if let piece = draft.piece {
            let end = corner(of: piece, in: size), frame = place(of: piece, in: size)
            if hypot(end.x - point.x, end.y - point.y) < Self.corner { return hold = .corner(piece, CGPoint(x: frame.midX, y: frame.midY)) }
            // What is chosen can be moved from under something else.
            if here.contains(piece) { return hold = .piece(piece) }
        }
        draft.piece = here.first
        hold = here.first.map { .piece($0) }
        isNewChoice = true
    }

    /// A click on what is chosen already goes on to what is under it.
    private func click(at point: CGPoint, in size: CGSize) {
        guard !isNewChoice, case .piece(let piece) = hold else { return }
        let here = pieces(at: point, in: size)
        if let index = here.firstIndex(of: piece) { draft.piece = here[(index + 1) % here.count] }
    }

    private func nudge(_ press: KeyPress) -> KeyPress.Result {
        guard let piece = draft.piece else { return .ignored }
        let far = press.modifiers.contains(.shift) ? 10.0 : 1
        let way: CGSize = switch press.key {
        case .leftArrow: CGSize(width: -far, height: 0)
        case .rightArrow: CGSize(width: far, height: 0)
        case .upArrow: CGSize(width: 0, height: -far)
        default: CGSize(width: 0, height: far)
        }
        draft.change("nudge \(piece)") { $0.move(piece, by: way) }
        return .handled
    }
}

// MARK: - A scene from a file

/// A scene that someone opened from a file, to look at before it is added.
struct OpenedScene: Identifiable {
    let id = UUID()
    let pack: Data, file: SceneFile, picture: CGImage

    /// The scene here that it would take the place of.
    @MainActor var replaces: Player? { Player.ifThere(file.id) }

    @concurrent static func read(_ url: URL) async throws -> OpenedScene {
        let isOpen = url.startAccessingSecurityScopedResource()
        defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
        guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= ScenePack.largest else { throw ScenePack.Problem.tooLarge }
        let pack = try Data(contentsOf: url), look = try ScenePack.preview(pack, size: CGSize(width: 380, height: 241))
        return OpenedScene(pack: pack, file: look.file, picture: look.picture)
    }
}

struct OpenedSceneSheet: View {
    let scene: OpenedScene
    let add: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(decorative: scene.picture, scale: 2).clipShape(.rect(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 6) {
                Text("Add “\(scene.file.name)”?").font(.title3.bold())
                Text("This scene comes from a file and not from the gallery, so nobody at Euphoria has looked at it. It can't run anything on your Mac or read anything from it. Add it if you like what it shows.")
                    .foregroundStyle(.secondary)
                if let old = scene.replaces { Text("It takes the place of “\(old.name)”, which you have already.").fontWeight(.medium) }
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(scene.replaces == nil ? "Add Scene" : "Replace") {
                    add()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}

/// A scene on its way to a file.
struct SceneExport: FileDocument {
    static let readableContentTypes = [UTType.euphoriaScene]
    let pack: Data

    init(pack: Data) { self.pack = pack }
    init(configuration: ReadConfiguration) throws { pack = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: pack) }
}
