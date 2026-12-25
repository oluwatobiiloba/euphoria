import AppKit
import EuphoriaKit

/// The scenes people can get. Euphoria asks for the list when the Scenes window opens and at no other time, and says
/// nothing about the person or what they have.
@MainActor @Observable
final class SceneGallery {
    enum State: Equatable { case waiting, loading, ready, failed(String) }

    private(set) var state = State.waiting
    private(set) var entries: [SceneCatalogue.Entry] = []
    private(set) var previews: [String: CGImage] = [:]
    /// The scenes that are on their way, by id.
    private(set) var arriving: Set<String> = []
    /// Why the last one didn't arrive.
    var problem: String?

    private let changed: (Player) -> Void
    @ObservationIgnored private let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral // no cookies, and nothing kept on disk
        settings.timeoutIntervalForRequest = 20
        return URLSession(configuration: settings)
    }()

    /// A public repository with nothing but scenes. To try out a gallery before it is public, point this at a folder:
    ///   defaults write com.novacaneapp.Euphoria galleryAddress "file:///some/folder/"
    /// Its list has to be signed all the same.
    private var address: URL {
        UserDefaults.standard.string(forKey: "galleryAddress").flatMap(URL.init) ?? URL(string: "https://raw.githubusercontent.com/oluwatobiiloba/euphoria-scenes/main/")!
    }

    init(changed: @escaping (Player) -> Void) { self.changed = changed }

    func load() async {
        guard state != .loading else { return }
        state = .loading
        do {
            entries = try SceneCatalogue.read(try await fetch(SceneCatalogue.fileName, upTo: 2_000_000)).scenes
            state = .ready
        } catch let error as SceneCatalogue.Problem {
            log.error("the gallery's list was turned down: \(error, privacy: .public)")
            state = .failed(error.localizedDescription)
        } catch {
            guard !Task.isCancelled else { return state = .waiting }
            log.error("could not get the gallery's list: \(error, privacy: .public)")
            state = .failed("The gallery can't be reached right now. The scenes you have still work.")
        }
        for entry in entries where previews[key(entry)] == nil && !Task.isCancelled {
            guard let data = try? await fetch(entry.previewPath, upTo: 3_000_000), SceneCatalogue.fingerprint(data) == entry.preview,
                  let source = CGImageSourceCreateWithData(data as CFData, nil), let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 960] as CFDictionary) else { continue }
            previews[key(entry)] = picture
        }
    }

    func preview(of entry: SceneCatalogue.Entry) -> CGImage? { previews[key(entry)] }
    private func key(_ entry: SceneCatalogue.Entry) -> String { "\(entry.id) \(entry.version)" }

    /// Gets a scene, or the newer version of one. It is only added if it is, to the last bit, the one that was signed.
    func get(_ entry: SceneCatalogue.Entry) async {
        guard entry.isForThisEuphoria, arriving.insert(entry.id).inserted else { return }
        defer { arriving.remove(entry.id) }
        do {
            let pack = try await fetch(entry.packPath, upTo: entry.size)
            guard pack.count == entry.size, SceneCatalogue.fingerprint(pack) == entry.pack else { throw ScenePack.Problem.damaged }
            let player = try await Self.add(pack, as: entry.id)
            log.notice("added the scene \(player.rawValue, privacy: .public), version \(entry.version, privacy: .public)")
            changed(player)
        } catch {
            log.error("could not add \(entry.id, privacy: .public): \(error, privacy: .public)")
            problem = error is ScenePack.Problem ? error.localizedDescription : "\(entry.name) couldn't be downloaded. Check your connection and try again."
        }
    }

    /// Checking and drawing a scene takes a moment, so that isn't done where it would hold up the windows.
    @concurrent private static func add(_ pack: Data, as id: String) async throws -> Player { try SceneLibrary.add(pack, as: id) }

    private func fetch(_ path: String, upTo limit: Int) async throws -> Data {
        let request = URLRequest(url: address.appending(path: path), cachePolicy: .reloadIgnoringLocalCacheData)
        let (file, answer) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: file) }
        if let answer = answer as? HTTPURLResponse, answer.statusCode != 200 { throw URLError(.badServerResponse) }
        guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= limit else { throw ScenePack.Problem.tooLarge }
        return try Data(contentsOf: file)
    }
}
