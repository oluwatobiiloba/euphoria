#!/bin/zsh
# Renders every finish and light of fourteen players, then their outlines, alone and with their tables, and shadows, leaving out any already there:
#   all.sh <output folder> [player …]
cd "${0:A:h}"
# While the display sleeps the graphics chip all but stops, and a picture runs out of time with a few samples in it.
caffeinate -d -i -w $$ &
out=$1; shift
rooms=(phone desk dial lounge tape lockers radio kitchen boom street hifi listening reel machines torch parlour trans parlour tele parlour gram floor juke diner deck sunroom pads booth)
typeset -A dark=(reel 240 juke 120) # how many samples their nights need, the darkest of these pictures, to come out as clean as the rest
tall=(reel juke) # stand on the floor, and run out of the picture
typeset -A room=($rooms)
players=(${@:-${(k)room}})
for p in $players; do
  # All but these four are twice as sharp, and lightly smoothed because of that.
  view='3640&view=player&tiles=6&smooth=1' samples=60 longest=150
  [[ $p == (juke|deck) ]] && samples=100 longest=240 # more in their rooms shines, and is grainy for longer
  [[ $p == (torch|trans|tele|gram) ]] && view='1820&view=player&tiles=4' samples=170 longest=90
  jobs=$(for f in 0 1 2 3; do for l in day dusk night; do [[ $l == night && -n $dark[$p] ]] && continue; [[ -s $out/$room[$p]-$l-$p-$f.png ]] || printf '["%s","%s","%s",%s],' $room[$p] $l $p $f; done; done)
  [[ -n $jobs ]] && node drive.mjs $out 8998 $view $samples "[${jobs%,}]" $longest | grep -v ANGLE
  jobs=$([[ -n $dark[$p] ]] && for f in 0 1 2 3; do [[ -s $out/$room[$p]-night-$p-$f.png ]] || printf '["%s","night","%s",%s],' $room[$p] $p $f; done)
  [[ -n $jobs ]] && node drive.mjs $out 8998 $view $dark[$p] "[${jobs%,}]" 400 | grep -v ANGLE
done
# The Hi-Fi's speakers shine on its tabletop. That needs many more samples, so that part is rendered again and joined on by pictures.sh.
if (( $players[(Ie)hifi] )); then
  jobs=$(for f in 0 1 2 3; do for l in day dusk; do [[ -s $out/band/listening-$l-hifi-$f.png ]] || printf '["listening","%s","hifi",%s],' $l $f; done; done)
  [[ -n $jobs ]] && node drive.mjs $out/band 8998 '910&view=player&tiles=2&smooth=1&crop=20,280,484,600' 400 "[${jobs%,}]" 170 | grep -v ANGLE
fi
# What stands on the floor is never put on other furniture, so all it needs is its own outline.
jobs=$(for p in $players; do [[ $p == (torch|trans|tele|gram) ]] || for x in none $room[$p]; do (( $tall[(Ie)$p] )) && [[ $x != none ]] && continue; [[ -s $out/$x-mask-$p.png ]] || printf '["%s","mask","%s"],' $x $p; done; done)
[[ -n $jobs ]] && node drive.mjs $out 8998 '3640&view=player&tiles=4' 40 "[${jobs%,}]" 60 | grep -v ANGLE
jobs=$([[ -s $out/flat-soft.png ]] || printf '["flat","soft",""],'; for p in ${players:|tall}; do for x in none-mask $room[$p]-mask flat-soft; do [[ -s $out/$x-$p.png ]] || printf '["%s","%s","%s"],' ${x%-*} ${x#*-} $p; done; done)
[[ -n $jobs ]] && node drive.mjs $out 8998 '1820&view=player&tiles=2' 40 "[${jobs%,}]" 60 | grep -v ANGLE
# The Turntable's arm by itself, and its outline. The app moves it over the record.
if (( $players[(Ie)deck] )) && [[ ! -s $out/arm/none-mask-arm.png ]]; then node drive.mjs $out/arm 8998 '3640&view=player&tiles=4' 200 '[["none","day","arm"],["none","mask","arm"]]' 60 | grep -v ANGLE; fi
# Some have earphones, headphones or batteries next to them. For a place without room for those, here are the outline and the shadow without.
for p in $players; do
  [[ $p == (phone|tape|trans) ]] || continue
  [[ -s $out/alone/none-mask-$p.png ]] || node drive.mjs $out/alone 8998 '3640&view=player&tiles=4&alone=1' 40 "[[\"none\",\"mask\",\"$p\"]]" 60 | grep -v ANGLE
  [[ -s $out/alone/flat-soft-$p.png ]] || node drive.mjs $out/alone 8998 '1820&view=player&tiles=2&alone=1' 40 "[[\"flat\",\"soft\",\"\"],[\"flat\",\"soft\",\"$p\"]]" 60 | grep -v ANGLE
done
