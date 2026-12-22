import EuphoriaKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

// How Euphoria appears in System Settings, under Wallpaper and under Screen Saver. These mirror Apple's private types: they are encoded
// here and decoded as the real ones, so a mismatch gives no entry rather than a crash.

private enum Nothing: String, Codable { case nothing }
private enum Disposability: Codable { case none }
private enum Badge: Codable { case dynamic }
private enum RefreshPolicy: Codable { case `default` }
private enum Thumbnail: Codable { case image(url: URL) }
private struct Identifier: Codable { var id: String }
private struct Models: Codable { var desktop: Model?, screenSaver: Model? }
private struct Model: Codable { var groups: [Group], refreshPolicy = RefreshPolicy.default, isModificationDisabled = false }
private struct Descriptor: Codable { var provider: String, identifier: String, files: [URL], configuration: Data }
private struct ChoiceID: Codable { var id: String, descriptor: Descriptor }
private struct Choice: Codable {
    var id: ChoiceID, provider: String, identifier: String, name: String?, localizedDescription: String
    var thumbnail: Thumbnail, isDownloaded = true, options: [Nothing] = []
}
private struct Item: Codable {
    var id: ChoiceID, localizedName: String, thumbnail: Thumbnail, choice: Choice
    var contentBadge = Badge.dynamic, showInTopLevel = true, sortOrder = 0, disposability = Disposability.none
}
private struct Group: Codable {
    var id: Identifier, items: [Item], localizedName: String, disposability = Disposability.none, sortOrder = -100
    var sortID: Identifier?, allChoiceID: ChoiceID?, shouldHideItemLabels: Bool? = false, contextMenu: Nothing?, thumbnail: Data?
}

@objc(EuphoriaSettingsModels)
private final class ModelsArchive: NSObject, NSSecureCoding {
    static let supportsSecureCoding = true
    let models: Models
    init(_ models: Models) { self.models = models }
    required init?(coder: NSCoder) { nil }
    func encode(with coder: NSCoder) {
        do { try (coder as? NSKeyedArchiver)?.encodeEncodable(models, forKey: "WallpaperSettingsViewModels") }
        catch { log.error("could not encode the settings: \(error, privacy: .public)") }
    }
}

func settingsReply() -> AnyObject? {
    guard let type = objc_getClass("WallpaperSettingsViewModelsXPC") as? AnyClass, let picture = thumbnail() else { return nil }
    let provider = Bundle.main.bundleIdentifier ?? "", name = "Euphoria"
    let id = ChoiceID(id: "euphoria", descriptor: Descriptor(provider: provider, identifier: "euphoria", files: [], configuration: Data("euphoria".utf8)))
    let choice = Choice(id: id, provider: provider, identifier: "euphoria", name: name, localizedDescription: "Classic music players that follow your music", thumbnail: .image(url: picture))
    let group = Group(id: Identifier(id: "euphoria"), items: [Item(id: id, localizedName: name, thumbnail: .image(url: picture), choice: choice)],
                      localizedName: name, sortID: Identifier(id: "com.apple.wallpaper.aerials"))
    do {
        // Not secure coding: this swaps one class for another on purpose, on data made and read right here.
        let model = Model(groups: [group])
        let data = try NSKeyedArchiver.archivedData(withRootObject: ModelsArchive(Models(desktop: model, screenSaver: model)), requiringSecureCoding: false)
        let reader = try NSKeyedUnarchiver(forReadingFrom: data)
        defer { reader.finishDecoding() }
        reader.requiresSecureCoding = false
        reader.decodingFailurePolicy = .setErrorAndReturn
        reader.setClass(type, forClassName: "EuphoriaSettingsModels")
        let answer = reader.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as AnyObject?
        if let error = reader.error { log.error("macOS's settings format has changed: \(error, privacy: .public)") }
        return answer
    } catch {
        log.error("could not describe the wallpaper: \(error, privacy: .public)")
        return nil
    }
}

private func thumbnail() -> URL? {
    let url = URL.documentsDirectory.appending(path: "euphoria.jpg")
    if FileManager.default.fileExists(atPath: url.path) { return url }
    try? FileManager.default.createDirectory(at: .documentsDirectory, withIntermediateDirectories: true)
    guard let picture = PlayerScene.picture(for: Look()),
          let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(output, picture, [kCGImageDestinationImageMaxPixelSize: 600] as CFDictionary)
    return CGImageDestinationFinalize(output) ? url : nil
}
