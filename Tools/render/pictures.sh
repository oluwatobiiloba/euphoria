#!/bin/zsh
# Turns the renders from all.sh into the kit's pictures: pictures.sh <all.sh's folder> <Resources/Players>
set -e
tools=${0:A:h}; bin=$(mktemp -d)
for s in heic shadow clean solid fire/join; do swiftc -O $tools/$s.swift -o $bin/${s:t} & done; wait
for p in phone dial tape radio boom hifi reel torch trans tele gram; do
  for f in 0 1 2 3; do for l in day dusk night; do for from in $1/*-$l-$p-$f.png(N); do
    # The first six and the Mainframe have fewer samples to a pixel, so they lose their last grain here. One at a time: it uses the graphics chip.
    [[ $p == (torch|trans|tele|gram) ]] || { $bin/clean 4 $from $bin/$p-$f-$l.png; from=$bin/$p-$f-$l.png }
    band=$1/band/listening-$l-$p-$f.png # the finer tabletop
    [[ -s $band ]] && { $bin/clean 4 $band $bin/band.png; $bin/join $from $bin/band.png 490 1904 $bin/$p-$f-$l-joined.png; from=$bin/$p-$f-$l-joined.png }
    $bin/heic $from $2/$p-$f-$l.heic 0.7 &
  done; done; done; wait
  for from in $1/*-mask-$p.png(N); do
    [[ $from == */none-mask-* ]] && continue # the player with its table
    $bin/solid $from $bin/$p-table.png; $bin/heic $bin/$p-table.png $2/$p-table.heic 0.9
  done
  if [[ -s $1/none-mask-$p.png ]]; then $bin/solid $1/none-mask-$p.png $bin/$p-mask.png; $bin/heic $bin/$p-mask.png $2/$p-mask.heic 0.9; if [[ -s $1/flat-soft-$p.png ]]; then $bin/shadow $1/flat-soft.png $1/flat-soft-$p.png $2/$p-shadow.heic; fi; fi
  if [[ -s $1/alone/none-mask-$p.png ]]; then $bin/solid $1/alone/none-mask-$p.png $bin/$p-alone.png; $bin/heic $bin/$p-alone.png $2/$p-alone-mask.heic 0.9; $bin/shadow $1/alone/flat-soft.png $1/alone/flat-soft-$p.png $2/$p-alone-shadow.heic; fi
done
