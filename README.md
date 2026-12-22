# Euphoria

Classic music players as a live Mac wallpaper, on the desktop, on the lock screen and as the screen saver. They
follow Spotify, Apple Music and music sent to the Mac over AirPlay, and their buttons and knobs work.

Needs macOS 26 or later. It has been tested on macOS 27 and, in a virtual Mac, on macOS 26. Euphoria uses private
macOS interfaces for the wallpaper and for controls on the lock screen, so a macOS update can break it, and it
can't go in the Mac App Store.

## Download

This is a beta, tested on one Mac and one virtual Mac so far. It needs an Apple silicon Mac.

1. **[Download Euphoria](https://github.com/oluwatobiiloba/euphoria/releases/download/v0.2.1/Euphoria-0.2.1.dmg)** and open the file.
2. Drag Euphoria into Applications, then open it from there.
3. Follow the welcome window: choose **Euphoria** in System Settings > Wallpaper, and allow it to control your
   music app. After that, Euphoria is in the menu bar, and
   **Check for Updates…** in its menu finds new versions.

All versions are under [Releases](https://github.com/oluwatobiiloba/euphoria/releases). Something wrong? Please [open an issue](https://github.com/oluwatobiiloba/euphoria/issues) with your macOS version.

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

- `EuphoriaKit/` is shared: the eleven players and their controls, how they are drawn, and the state file.
- `Wallpaper/` is the wallpaper extension. macOS runs it, and it draws what the state file says.
- `WallpaperHost/` is a small app that only holds the extension, inside Euphoria.app. macOS registers an app's
  extensions afresh each time the app opens, which stops a wallpaper that is showing.
- `App/` is the menu bar app. It reads the music apps, writes the state file, and puts an invisible window
  over each control, because a wallpaper can't be clicked.
- `AirPlay/` is a small library that follows music another device plays on this Mac. macOS only tells its own
  programs about that music, so the app has one of them, perl, load it.
- `Tools/release.sh` makes a signed and notarized disk image, and `appcast.xml`, which installed copies read to
  find updates.
- `Tools/render/` makes the pictures in 3D, with a path tracer in headless Chrome.
  After `npm install` there, this renders a red torch radio in daylight, with sample music on its displays:
  `node drive.mjs out 8990 '1200&view=player&demo=1&tiles=3' 90 '[["parlour","day","torch",0]]'`
  Add `&crop=290,550,250,415` to render only that part of the picture, for a close look.
  `all.sh <folder>` renders every finish and light of ten players, their outlines and their shadows, and
  `pictures.sh <folder> <Resources/Players>` turns them into the kit's pictures. The app icon is `view=icon`.
  The eleventh, the radio over the fire, is `hearth.sh`: photographs, and a simulated fire filmed in each light.
  It needs `assets.py` first, which downloads the photo scans it is made of.

Tests: `cd EuphoriaKit && swift test`. To look at every player: `SNAPSHOTS=/some/folder swift test`.
