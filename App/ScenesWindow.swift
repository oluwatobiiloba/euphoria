import EuphoriaKit
import SwiftUI

/// The scenes people have, and those they can get.
struct ScenesWindow: View {
    @Bindable var model: AppModel
    @State private var pictures: [Player: (look: Look, image: CGImage)] = [:]
    @State private var leaving: Player?

    nonisolated static let card = CGSize(width: 212, height: 135)

    private var gallery: SceneGallery { model.gallery }
    /// Those that aren't here yet, or only in an older version.
    private var new: [SceneCatalogue.Entry] { gallery.entries.filter { (Player.ifThere($0.id)?.version ?? 0) < $0.version } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Scenes").font(.title.bold()).fontWidth(.expanded)
                    Text("Every scene is a player in a room of its own. Click one to put it on your desktop.").foregroundStyle(.secondary)
                }
                section("In the Gallery") { galleryContent }
                ForEach(Player.grouped(model.players), id: \.title) { title, players in
                    section(title ?? "On This Mac") { grid { ForEach(players) { card($0) } } }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 500, minHeight: 420)
        .ordinaryAppWhileOpen()
        .task { await gallery.load() }
        .task(id: Shown(look: model.look, players: model.players)) { await draw() }
        .alert("That scene can't be added", isPresented: Binding { gallery.problem != nil } set: { if !$0 { gallery.problem = nil } }) {} message: { Text(gallery.problem ?? "") }
        .confirmationDialog("Remove “\(leaving?.name ?? "")”?", isPresented: Binding { leaving != nil } set: { if !$0 { leaving = nil } }, presenting: leaving) { player in
            Button("Remove", role: .destructive) { model.removeScene(player) }
        } message: { Text($0.isOwn ? "This scene is only on this Mac. It can't be brought back." : "You can get it from the gallery again.") }
    }

    private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content()
        }
    }

    private func grid(@ViewBuilder _ cards: () -> some View) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.card.width, maximum: Self.card.width), spacing: 16, alignment: .top)], alignment: .leading, spacing: 18, content: cards)
    }

    // MARK: The gallery

    @ViewBuilder private var galleryContent: some View {
        if !new.isEmpty {
            grid { ForEach(new) { card($0) } }
        } else {
            switch gallery.state {
            case .waiting, .loading:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Looking for new scenes…").foregroundStyle(.secondary)
                }
            case .failed(let reason):
                HStack {
                    Text(reason).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button("Try Again") { Task { await gallery.load() } }
                }
            case .ready: Text(gallery.entries.isEmpty ? "There are no scenes in the gallery yet." : "You have every scene in the gallery.").foregroundStyle(.secondary)
            }
        }
    }

    private func card(_ entry: SceneCatalogue.Entry) -> some View {
        let isHere = Player.ifThere(entry.id) != nil
        return VStack(alignment: .leading, spacing: 7) {
            Picture(image: gallery.preview(of: entry), isChosen: false).help(entry.about ?? entry.name)
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.name).font(.callout.weight(.medium)).lineLimit(1)
                    Text(details(of: entry)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 6)
                if gallery.arriving.contains(entry.id) {
                    ProgressView().controlSize(.small).accessibilityLabel("Getting \(entry.name)")
                } else if entry.isForThisEuphoria {
                    Button(isHere ? "Update" : "Get") { Task { await gallery.get(entry) } }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .accessibilityLabel("\(isHere ? "Update" : "Get") \(entry.name)")
                }
            }
        }
        .frame(width: Self.card.width)
    }

    private func details(of entry: SceneCatalogue.Entry) -> String {
        guard entry.isForThisEuphoria else { return "Needs a newer Euphoria" }
        return ([entry.author] + [Int64(entry.size).formatted(.byteCount(style: .file))]).compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: What is on this Mac

    private func card(_ player: Player) -> some View {
        let isChosen = player == model.look.player
        return VStack(alignment: .leading, spacing: 7) {
            Button { model.look.player = player } label: { Picture(image: pictures[player]?.image, isChosen: isChosen) }
                .buttonStyle(.plain)
                .accessibilityLabel(player.name)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            HStack(alignment: .firstTextBaseline) {
                Text(player.name).font(.callout.weight(isChosen ? .semibold : .medium)).lineLimit(1)
                Spacer(minLength: 6)
                if !Player.builtIn.contains(player) {
                    Button("Remove", systemImage: "trash") { leaving = player }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Remove \(player.name) from this Mac")
                        .accessibilityLabel("Remove \(player.name)")
                }
            }
        }
        .frame(width: Self.card.width)
    }

    private struct Shown: Equatable { let look: Look, players: [Player] }

    /// Each player in its own room, in the finish it has now.
    private func draw() async {
        for player in model.players {
            var look = model.look
            (look.player, look.background, look.stand) = (player, nil, nil)
            guard pictures[player]?.look != look, !Task.isCancelled else { continue }
            if let image = await Self.picture(of: look, playing: model.state.playback) { pictures[player] = (look, image) }
        }
    }

    @concurrent private static func picture(of look: Look, playing playback: PlaybackState) async -> CGImage? {
        PlayerScene.still(of: look, playing: playback, size: card, scale: 2)
    }

    private struct Picture: View {
        let image: CGImage?, isChosen: Bool

        var body: some View {
            ZStack {
                Color(white: 0.16)
                if let image { Image(decorative: image, scale: 2).resizable().scaledToFill() }
            }
            .frame(width: ScenesWindow.card.width, height: ScenesWindow.card.height)
            .clipShape(.rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(isChosen ? Color.novacane : .white.opacity(0.12), lineWidth: isChosen ? 3 : 1) }
            .contentShape(.rect)
        }
    }
}
