import Foundation
@testable import EuphoriaKit

/// The players that tests go through: those inside Euphoria, and with SCENES=/some/folder also every scene in there.
/// Scenes that whoever runs the tests has added to their own Euphoria are left out, and left alone: tests add and remove
/// theirs in a folder of their own.
let everyPlayer: [Player] = {
    let files = FileManager.default, folder = files.temporaryDirectory.appending(path: "euphoria-scenes-\(ProcessInfo.processInfo.processIdentifier)")
    try? files.removeItem(at: folder)
    if let scenes = ProcessInfo.processInfo.environment["SCENES"] { try! files.copyItem(at: URL(filePath: scenes).resolvingSymlinksInPath(), to: folder) } else { try! files.createDirectory(at: folder, withIntermediateDirectories: true) }
    SceneLibrary.folder = folder
    atexit { try? FileManager.default.removeItem(at: SceneLibrary.folder) }
    return Player.builtIn + SceneLibrary.added()
}()

/// The first scene that isn't inside Euphoria. Its tests only run if SCENES has it.
let mainframe = Player("reel")
