# How to make a scene

A scene is a folder with a `scene.json` and pictures. It describes a player, and holds no code. The ones inside Euphoria
are the best examples: `EuphoriaKit/Sources/EuphoriaKit/Resources/Players/*.json`. There the pictures' names begin with
the player's id. In a scene of its own they don't.

People can also make one in Euphoria itself, from a picture: see `App/SceneMaker.swift`. Those have an id that begins with
`own-`, which a scene for the gallery can't have.

## Shipping one

    Tools/scene.sh check ../euphoria-scenes/scenes/reel
    Tools/scene.sh draw ../euphoria-scenes/scenes/reel /tmp/reel
    Tools/scene.sh add ../euphoria-scenes/scenes/reel "A tape unit from a 1970s machine room."

Look at what `draw` made, then commit and push `euphoria-scenes`. The scene is in everyone's gallery within about five
minutes, without a new version of Euphoria. To improve one later, raise `version` in its `scene.json` and add it again.

A new *kind* of part needs a new version of Euphoria: raise `SceneFile.newestFormat` with it, and `format` in the scenes
that use it. Older copies then say that the scene needs a newer Euphoria.

## Pictures

All are HEIC, in the shape of 1040 by 660, and 3640 pixels wide at best. 5200 is the most.

- `0-day.heic`, `0-dusk.heic`, `0-night.heic`, `1-day.heic` and so on: the photograph for each finish and light. Only the
  `day` ones are needed. Without the others, day is shown all the time.
- `mask.heic`: white where the player is, black elsewhere. With it, people can put their own picture behind the player.
- `table.heic`: the same for the player with its table. Without it, `mask` is used.
- `shadow.heic`: the player's shadow on white. Needed, with `mask`, if `standsOnFurniture` is on.
- `alone-mask.heic`, `alone-shadow.heic`: without what lies next to the player, if `hasExtras` is on.
- Films such as `fire-day.mov`, `fire-dusk.mov` and `fire-night.mov`: HEVC at 30 frames a second, without a seam.

`Tools/render/all.sh` and `pictures.sh` make all of these for the players modelled in `Tools/render/scene.js`.
A picture that a part draws can be see-through, like the Turntable's arm: `Tools/render/piece.swift` cuts one out.

## Places

The photograph is 1040 wide and 660 high, from x -120 to 920 and y -60 to 600, with y pointing down. Everything that
moves has to be inside x 0 to 800 and y 0 to 600. An area is `[x, y, width, height]`, and something round `[x, y, radius]`.

`depth` moves and sizes a part as the camera sees it: 0 is the player's face, more is further back, and less is nearer.
One is a hundred units of the model. Leave it out for a flat photograph.

## Colours

`"#ff8800"`, or `"#ff8800@0.5"` to let half of what is under it through. `colours` can name some that depend on the finish
(`"ring": ["#39c6ff", "#ff4fa3"]`) or the light (`"paint": {"day": "#…", "dusk": "#…", "night": "#…"}`). Use them by name:
`"ring"`, `"ring@0.5"`.

## Buttons

`does` is one of `playPause`, `next`, `previous`, `volumeUp`, `volumeDown`, `seek` (jumps to where it is clicked), `jump`
(to the share of the track in `to`), `volumeKnob` and `positionKnob` (both are turned by dragging). Later ones lie on top.

`sounds` says what they sound like: `press` for all of them, and if they differ `play`, `pause`, `skip`, `jump` and `tune`,
each a list of `key`, `button`, `wind`, `station`, `needleDown` and `needleUp`.

Buttons and parts with the same number in `piece` belong together, for whatever changes scenes by hand.

## Parts

Later ones lie on top. A part with a `blend`, and each `lamp`, `pulse` and `equaliser`, brings a copy of the photograph under
its whole `frame` with it, and so hides the parts before it there: put large ones first.

- `display`: `frame`, `draw`. Whatever shows what is playing. `blend` is `multiply` for what is printed on the photograph
  and `screen` for what shines through it. `lamp`, `pulse` and `equaliser` are `screen` unless they say `normal`, which
  shows better on a bright photograph. `room: true` if it is on the wall, and goes when the room does.
- `bar`: `frame`, `colour`. Fills from the left as the track plays.
- `knob`: `at`, `turns` (`volume` or `position`), `draw`.
- `slider`: `frame`, `distance`, `draw`. Moves right over the length of the track.
- `hand`: `at`, `draw`, and `from` and `to` in degrees. Turns once from one to the other over the track.
- `reel`: `at`. A round piece of the photograph that turns while music plays.
- `record`, `label`, `platter`: `at`. The cover as a record's label, as a ring with a `hole`, or lying flat (`squash`).
- `lamp`: `frame`, `draw`. On while music plays.
- `pulse`: `frame`, `draw`. A light that follows the drums and the bass, or a `band` from 0, the bass, to 15.
- `cone`: `at`. A speaker.
- `equaliser`: `frame`, `bars` (16 at most), `spacing`, `width`, `draw`.
- `needle`: `frame`, `pivot`, `length`, `channel` (0 or 1). A meter.
- `film`: `frame`, `film`. `flare`: `frame`, `strength`, `draw`. A fire, and its glow.

## Drawings

`draw` is a list, drawn in order. Each has exactly one of these:

- `fill`: an area, with `colour`, `radius`, and `grows` if it is only as wide as what has played.
- `circle`: `[x, y, radius]`, with `colour`.
- `gradient` (downwards) and `glow` (from the middle): an area, with `stops` such as `[[0, "#ffffff"], [1, "#ffffff@0"]]`.
- `text`: with `at` (where its line begins), `size`, `font` (`display`, `handwriting`, `print`, `printBold`), `colour`, and
  `align` and `glowing`. It can hold `{title:20}` and `{artist:20}`, with how many letters fit before they scroll,
  `{elapsed}`, `{remaining}`, `{volume}`, and a counter's `{minuteTens}{minuteOnes}{secondTens}{secondOnes}`.
- `cover`: an area for the artwork, with `radius`, and `soft` for how few pixels wide it is, to put it out of focus.
- `picture`: the name of a HEIC in the scene without its ending, and the `area` it goes in.
- `symbol`: `play`, `pause`, `playPause`, `next`, `previous`, `plus` or `minus`, with the `area` it fills and its `colour`.
- `mark`: the line on a knob, above its middle, with `radius`, `length` and `width`.
- `grid`: an area with lines `every` so far, `line` thick, `across` or `down`.
- `spool`: tape round a hub, with the radius it goes `from` and `to`.
- `clip`: an area that cuts off what is in its own `draw`. `times`: repeats its `draw`, moved on `by` `[x, y]` each time.
- `blend`: how everything after it lies over what is there.
