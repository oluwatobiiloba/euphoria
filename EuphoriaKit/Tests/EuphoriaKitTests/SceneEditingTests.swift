import AppKit
import Foundation
import ImageIO
import Testing
@testable import EuphoriaKit

/// Scenes that people make themselves: whatever they do to one, it has to stay a scene that can be saved.
@Suite struct SceneEditingTests {
    private static let room = SceneFile.room.insetBy(dx: -0.01, dy: -0.01)

    @Test func startsWithWhatIsNeeded() {
        let file = SceneFile.beginning(id: "own-new", name: "New")
        #expect(file.check() == [])
        #expect(file.pieces.map(file.name) == ["Cover", "Title", "Artist", "Progress Bar", "Previous Button", "Play Button", "Next Button"])
        #expect(file.buttons.count == 4 && file.buttons.allSatisfy { $0.piece != nil } && file.parts.allSatisfy { $0.piece != nil })
    }

    @Test(arguments: SceneFile.Addition.allCases) func everythingCanBeAddedMovedAndSized(addition: SceneFile.Addition) throws {
        var file = SceneFile.beginning(id: "own-new", name: "New")
        let before = file, piece = file.add(addition)
        #expect(file.check() == [] && file.name(of: piece) == addition.name && Self.room.contains(file.frame(of: piece)))
        #expect(file.pieces.last == piece || !file.buttons.filter { $0.piece == piece }.isEmpty)

        // There and back again.
        let start = file, frame = file.frame(of: piece)
        file.move(piece, by: CGSize(width: 7, height: -9))
        #expect(abs(file.frame(of: piece).minX - frame.minX - 7) < 0.001 && abs(file.frame(of: piece).minY - frame.minY + 9) < 0.001)
        file.move(piece, by: CGSize(width: -7, height: 9))
        file.resize(piece, by: 1.25)
        #expect(abs(file.frame(of: piece).width / frame.width - 1.25) < 0.001 && abs(file.frame(of: piece).midX - frame.midX) < 0.001)
        file.resize(piece, by: 0.8)
        #expect(abs(file.frame(of: piece).width - start.frame(of: piece).width) < 0.001)

        // Its button goes with it, and nothing else does.
        file.move(piece, by: CGSize(width: -20, height: -20))
        for button in file.buttons where button.piece == piece { #expect(try file.frame(of: piece).insetBy(dx: -12, dy: -12).contains(#require(Control(button)).area)) }
        for other in before.pieces { #expect(file.frame(of: other) == before.frame(of: other)) }

        file.remove(piece)
        #expect(file == before)
    }

    /// Whatever someone does with the mouse.
    @Test func neverLeavesThePicture() {
        var random = Seeded(state: 11)
        for _ in 0..<60 {
            var file = SceneFile.beginning(id: "own-new", name: "New")
            for _ in 0..<Int.random(in: 0...6, using: &random) { file.add(SceneFile.Addition.allCases.randomElement(using: &random)!) }
            for _ in 0..<40 {
                let piece = file.pieces.randomElement(using: &random)!
                switch Int.random(in: 0...3, using: &random) {
                case 0: file.move(piece, by: CGSize(width: .random(in: -2000...2000, using: &random), height: .random(in: -2000...2000, using: &random)))
                case 1: file.resize(piece, by: .random(in: 0.001...1, using: &random))
                case 2: file.resize(piece, by: .random(in: 1...50, using: &random))
                default: file.paint(piece, .random(in: 0...0xffffff, using: &random))
                }
                #expect(Self.room.contains(file.frame(of: piece)), "\(file.name(of: piece)) \(file.frame(of: piece))")
            }
            #expect(file.check() == [], "\(file.check())")
        }
    }

    @Test func changesColoursAndLetters() {
        var file = SceneFile.beginning(id: "own-new", name: "New")
        let title = file.pieces[1], bar = file.pieces[3], play = file.pieces[5], light = file.add(.light)
        for piece in [title, bar, play, light] {
            #expect(file.colour(of: piece) == 0xffffff)
            file.paint(piece, 0x12ab34)
            #expect(file.colour(of: piece) == 0x12ab34, "\(file.name(of: piece))")
            file.paint(piece, 0x000000) // the same as the shade behind it
            file.paint(piece, 0xff0000)
        }
        // The shade behind a button and a bar stays, and a light still fades away.
        #expect(file.parts.filter { $0.piece == play }.first?.draw?.first?.colour == SceneFile.Colour("#000000@0.45"))
        #expect(file.parts.filter { $0.piece == bar }.first?.draw?.first?.colour == SceneFile.Colour("#000000@0.45"))
        #expect(file.parts.last?.draw?.first?.stops?.map(\.colour) == [SceneFile.Colour("#ff0000")!, SceneFile.Colour("#ff0000@0.6")!, SceneFile.Colour("#ff0000@0")!])
        #expect(file.colour(of: file.pieces[0]) == nil && file.font(of: file.pieces[0]) == nil) // a cover has neither
        #expect(file.font(of: title) == .printBold)
        file.setFont(title, .handwriting)
        #expect(file.font(of: title) == .handwriting && file.font(of: file.pieces[2]) == .print && file.check() == [])
    }

    /// Someone's own photograph, large, lying on its side and with the place it was taken in it.
    @Test func takesOnlyThePictureItself() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "euphoria-photo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let context = try #require(CGContext(data: nil, width: 3000, height: 4000, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout))
        context.setFillColor(hex(0x0000ff)); context.fill([CGRect(x: 0, y: 0, width: 3000, height: 4000)])
        context.setFillColor(hex(0xff0000)); context.fill([CGRect(x: 0, y: 0, width: 1500, height: 4000)]) // red on the left
        let photo = folder.appending(path: "photo.jpg"), file = try #require(CGImageDestinationCreateWithURL(photo as CFURL, "public.jpeg" as CFString, 1, nil))
        let facts: [CFString: Any] = [kCGImagePropertyOrientation: 6, kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 6.45, kCGImagePropertyGPSLatitudeRef: "N"], kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "Camera"]]
        CGImageDestinationAddImage(file, try #require(context.makeImage()), facts as CFDictionary)
        #expect(CGImageDestinationFinalize(file))

        try ScenePack.savePhotograph(photo, light: .day, in: folder)
        let source = try #require(CGImageSourceCreateWithURL(folder.appending(path: "0-day.heic") as CFURL, nil)), saved = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(saved[kCGImagePropertyGPSDictionary] == nil && (saved[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFMake] == nil && (saved[kCGImagePropertyOrientation] as? Int ?? 1) == 1)
        let picture = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(picture.width == 3640 && abs(Double(picture.width) / Double(picture.height) - 1040.0 / 660) < 0.002)
        // Turned upright, its left is at the top.
        let pixels = NSBitmapImageRep(cgImage: picture)
        #expect(try #require(pixels.colorAt(x: 1800, y: 100)).redComponent > 0.8 && #require(pixels.colorAt(x: 1800, y: picture.height - 100)).blueComponent > 0.8)

        // It is a scene with that alone, and can be packed, looked at, added, copied and changed.
        var scene = SceneFile.beginning(id: "own-photo", name: "Photo")
        for addition in SceneFile.Addition.allCases { scene.add(addition) }
        let pack = try ScenePack.pack(scene, in: folder)
        #expect(!pack.contains(Data("Camera".utf8)))
        let look = try ScenePack.preview(pack, size: CGSize(width: 212, height: 135))
        #expect(look.file == scene && look.picture.width == 424)
        #expect(throws: (any Error).self) { try ScenePack.savePhotograph(folder.appending(path: "scene.json"), light: .day, in: folder) }
        #expect(throws: (any Error).self) { try ScenePack.savePhotograph(folder.appending(path: "nothing.jpg"), light: .day, in: folder) }
        scene.id = "reel"
        #expect(throws: (any Error).self) { try ScenePack.preview(ScenePack.pack(scene, in: folder), size: CGSize(width: 212, height: 135)) } // not someone's own
    }

    /// Everything is drawn again for each step of the mouse, so that has to be quick.
    @Test func followsTheMouse() throws {
        let folder = try SceneLibraryTests.scene("own-quick")
        defer { try? FileManager.default.removeItem(at: folder) }
        var scene = SceneFile.beginning(id: "own-quick", name: "Quick")
        for addition in SceneFile.Addition.allCases { scene.add(addition) }
        let photograph = try #require(CGContext(data: nil, width: 1664, height: 1056, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout)?.makeImage())
        var times: [Duration] = []
        for step in 0..<20 {
            scene.move(scene.pieces[0], by: CGSize(width: step % 2 == 0 ? 3 : -3, height: 0))
            let source = SceneSource(making: scene, in: folder, photograph: photograph)
            times.append(try ContinuousClock().measure { _ = try #require(PlayerScene(look: Look(player: Player("own-quick"), finish: 0), size: CGSize(width: 780, height: 495), scale: 2, source: source, finish: 0)) })
        }
        let usual = times.sorted()[10]
        print("one step takes \(usual)")
        #expect(usual < .milliseconds(120))
    }
}

/// The same numbers every time, so that a failure can be looked at again.
private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9e3779b97f4a7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return z ^ (z >> 31)
    }
}
