# Euphoria

Classic music players as a live Mac wallpaper, on the desktop, on the lock screen and as the screen saver. They
follow Spotify, Apple Music, music sent to the Mac over AirPlay and anything else that plays, such as a browser,
and their buttons and knobs work.

Needs macOS 26 or later. Versions 0.3 to 0.5.0 have been tested on macOS 27, and 0.2.1 also on macOS 26, in a
virtual Mac. Euphoria uses private macOS interfaces for the wallpaper and for controls on the lock
screen, so a macOS update can break it, and it can't go in the Mac App Store.

## Download

This is a beta, tested on one Mac and one virtual Mac so far. It needs an Apple silicon Mac.

1. **[Download Euphoria](https://github.com/oluwatobiiloba/euphoria/releases/download/v0.5.0/Euphoria-0.5.0.dmg)** and open the file.
2. Drag Euphoria into Applications, then open it from there.
3. Follow the welcome window: choose **Euphoria** in System Settings > Wallpaper, and allow it to control your
   music app. After that, Euphoria is in the menu bar, and
   **Check for Updates…** in its menu finds new versions.

All versions are under [Releases](https://github.com/oluwatobiiloba/euphoria/releases). Something wrong? Please [open an issue](https://github.com/oluwatobiiloba/euphoria/issues) with your macOS version.

## What it hears

The meters move to a made-up beat, unless you turn on **Meters Follow the Real Sound**. macOS then asks whether
Euphoria may record system audio. It hears only the app that plays your music, only while a player with meters is
showing, and never the microphone. Apple's own apps hand their sound to a part of macOS when it goes to AirPlay
speakers, so for them it hears that part too. The sound stays in memory until the song ends, and is never saved or
sent anywhere.

Of a song from Spotify, Apple Music or AirPlay that it heard to the end, it keeps an outline: how loud each of 16
bands was, and on macOS 27 where the drums and the bass were, which Apple's MusicUnderstanding finds on your Mac.
When the song comes back, it listens until it has found its place, usually within half a minute, and then stops.
The outlines are in `~/Library/Application Support/Euphoria/Heard`, under names that don't show the song. Turning
the switch off deletes them.

## Scenes

Each player and its room is a scene. **Scenes…** in the menu shows those you have and a gallery of new ones, which come
without a new version of Euphoria. Euphoria asks for the gallery's list when you open that window and at no other time,
from GitHub, and sends nothing about you. A scene only describes a player: it holds pictures and no code, and Euphoria
only takes those from the gallery that its makers signed. Added scenes are in
`~/Library/Application Support/Euphoria/Scenes`. **New Scene…** makes one from a picture of your own. It stays on your Mac
unless you save it as a file and send it to someone, and what a camera writes in a photograph, such as the place, isn't in
that file. The gallery is a repository of its own,
[euphoria-scenes](https://github.com/oluwatobiiloba/euphoria-scenes), and `Tools/scenes.md` says how to make a scene.

## Build

    brew install xcodegen
    Tools/build.sh
    open build/Euphoria.app

Then choose **Euphoria** in System Settings > Wallpaper. If the build script says the wallpaper changed, the
desktop goes dark for a few seconds the next time Euphoria opens, while it gets macOS to load the new version.

## Website

`site/` is the website, as plain files with nothing to build. `npx wrangler pages dev` shows it on this Mac, and
`npx wrangler pages deploy` puts it on Cloudflare Pages. Its players are drawn by a JavaScript copy of EuphoriaKit's
drawing, in `site/js/`, so a change to a player's parts or controls has to be made there too. After a change to the
pictures, make the website's again:
`swiftc -O Tools/site/pictures.swift -o /tmp/pictures && /tmp/pictures EuphoriaKit/Sources/EuphoriaKit/Resources/Players site/pictures`

## How it fits together

- `EuphoriaKit/` is shared: the eleven players inside Euphoria, how scenes are read, checked and drawn, and the state file.
  What a player looks like and what its buttons do is all in its scene's file, `Resources/Players/<player>.json`.
- `Tools/scene.sh` checks a scene, packs it, and adds it to the gallery, signed with a key of its own.
- `Wallpaper/` is the wallpaper extension. macOS runs it, and it draws what the state file says.
- `WallpaperHost/` is a small app that only holds the extension, inside Euphoria.app. macOS registers an app's
  extensions afresh each time the app opens, which stops a wallpaper that is showing.
- `App/` is the menu bar app. It reads the music apps, writes the state file, and puts an invisible window
  over each control, because a wallpaper can't be clicked.
- `App/FurnitureFinder.swift` finds what a player can stand on in someone's own picture. A small model by Apple in
  `App/Models/` names the furniture and Vision cuts it out, once for each picture and only in the app: the wallpaper
  just reads where the players ended up. `EuphoriaKit`'s `Furniture` works out where and how large that is.
- `App/SoundFollower.swift` listens for the meters. The app writes the levels to a small file that the wallpaper has
  in memory too, 40 times a second, or 20 once it knows the song and has stopped listening.
- Power goes into redrawing the screen, not into Euphoria itself, so everything on a player moves in the same frame:
  30 times a second, or 20 on the battery, in Low Power Mode or when the Mac is hot (`App/PowerWatch.swift`). An
  endless Core Animation would run at the display's full rate, so there is none, and a test makes sure of it. While
  windows cover the whole player, nothing moves (`App/SightWindow.swift`).
- `NowPlaying/` is a small library that follows whatever plays on this Mac, or over AirPlay. macOS only tells its
  own programs about that, so the app has one of them, perl, load it.
- `Tools/release.sh` makes a signed and notarized disk image, and `appcast.xml`, which installed copies read to
  find updates.
- `Tools/render/` makes the pictures in 3D, with a path tracer in headless Chrome.
  After `npm install` there, this renders a red torch radio in daylight, with sample music on its displays:
  `node drive.mjs out 8990 '1200&view=player&demo=1&tiles=3' 90 '[["parlour","day","torch",0]]'`
  Add `&crop=290,550,250,415` to render only that part of the picture, for a close look.
  `all.sh <folder>` renders every finish and light of eleven players, their outlines (alone, with their tables, and without
  what lies next to them) and their shadows, and
  `pictures.sh <folder> <Resources/Players>` turns them into the kit's pictures. The app icon is `view=icon`.
  With a player's name at the end, `pictures.sh` makes those of one scene for the gallery, such as the Mainframe's (`reel`).
  The radio over the fire is `hearth.sh`: photographs, and a simulated fire filmed in each light.
  It needs `assets.py` first, which downloads the photo scans it is made of.

Tests: `cd EuphoriaKit && swift test`, with `SCENES=<folder of scenes>` in front to put those through the same tests. To look at every player: `SNAPSHOTS=/some/folder swift test`.
