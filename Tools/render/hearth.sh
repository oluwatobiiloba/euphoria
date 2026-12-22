#!/bin/zsh
# Makes everything the Fireside Radio needs, leaving out steps already done: hearth.sh <output folder> <Resources/Players>
# Run assets.py first. The fire is simulated once and filmed in each light, 3.5 pixels to a picture unit like the photographs.
set -e
tools=${0:A:h}; mkdir -p $1; out=${1:A} into=${2:A} bin=$(mktemp -d); cd $tools
for s in fire/burn fire/film fire/join fire/mend clean heic; do swiftc -O $s.swift -o $bin/${s:t} & done; wait
render() { node drive.mjs "$@" 2>&1 | { grep -v ANGLE || true } }
opening='1960&view=player&crop=120,680,372,600' lights=(day dusk night)

# 1. The room in each light, then only the radio in each finish.
todo=(); for l in $lights; do [[ -s $out/photos/hearth-$l-hearth-0.png ]] || todo+="[\"hearth\",\"$l\",\"hearth\",0]"; done
(( $#todo )) && render $out/photos 8991 '3640&view=player&tiles=6&smooth=1' 200 "[${(j:,:)todo}]" 1500
todo=(); for f in 0 1 2 3; do for l in $lights; do [[ -s $out/photos/radio/hearth-$l-hearth-$f.png ]] || todo+="[\"hearth\",\"$l\",\"hearth\",$f]"; done; done
(( $#todo )) && render $out/photos/radio 8991 '1120&view=player&tiles=3&smooth=1&crop=240,560,40,380' 200 "[${(j:,:)todo}]" 1500
[[ -s $out/photos/hearth-mask-hearth.png ]] || render $out/photos 8991 '1820&view=player&tiles=2' 40 '[["hearth","mask","hearth"]]' 300

# 2. The opening with one light at a time: the room without the fire, the fire's left, middle and right, and the coals.
for q in $^lights:base night:{L1,L2,L3,E}; do l=${q%:*} p=${q#*:}
  [[ -s $out/layers/hearth-$l-none-$p-1960x798.bin ]] || render $out/layers 8992 "$opening&tiles=2&raw=1&pass=$p&fire=1" 220 "[[\"hearth\",\"$l\",\"none\",0]]" 1500
done
[[ -s $out/depth/hearth-night-none-depth-1960x798.bin ]] || render $out/depth 8992 "$opening&tiles=1&raw=depth" 1 '[["hearth","night","none",0]]' 100

# 3. The fire: 8 seconds, and one more that fades into the first.
[[ -s $out/fire.bin.json ]] || BURN=2.3 BUOY=40 MUCH=.5 CELL=.0115 WARM=60 $bin/burn $out/depth/hearth-night-none-depth-1960x798.bin 1960 798 270 $out/fire.bin

# 4. Put together.
mkdir -p $out/clean $out/film
for l in $lights; do
  $bin/clean 3 $out/photos/hearth-$l-hearth-0.png $out/clean/room-$l.png
  for f in 0 1 2 3; do
    $bin/clean 3 $out/photos/radio/hearth-$l-hearth-$f.png $out/clean/radio-$f-$l.png
    $bin/join $out/clean/room-$l.png $out/clean/radio-$f-$l.png 1260 350 $out/clean/joined-$f-$l.png
    $bin/mend $out/clean/joined-$f-$l.png $out/clean/$f-$l.png 700 1508 2300 24 # the fire draws a hard line of light under the beam
  done
  PHOTO=$out/clean/0-$l.png MBPS=9 $bin/film $out/layers $l 1960 798 $out/fire.bin 240 30 $into/hearth-fire-$l.mov $out/film
  for f in 0 1 2 3; do $bin/heic $out/clean/$f-$l.png $into/hearth-$f-$l.heic 0.7; done
done
$bin/heic $out/photos/hearth-mask-hearth.png $into/hearth-mask.heic 0.9
