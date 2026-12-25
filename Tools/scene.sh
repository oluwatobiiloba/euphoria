#!/bin/zsh
# Puts a scene in the gallery, from where people get it without a new version of Euphoria. Tools/scenes.md says how to
# make one.
#
#   Tools/scene.sh check <scene>              says what is wrong with a scene, if anything
#   Tools/scene.sh draw <scene> <folder>      draws every finish and light, to look at
#   Tools/scene.sh add <scene> [about]        checks it, packs it, and adds it to the gallery's signed list. `about` is a
#                                             line for people to read. For a new version, raise "version" in scene.json
#   Tools/scene.sh remove <id>                takes it out of the gallery. People who have it keep it
#   Tools/scene.sh verify                     looks through the whole gallery, as people will get it
#   Tools/scene.sh key                        makes the key that scenes are signed with, once
#
# <scene> is a folder with a scene.json and its pictures. The gallery is a repository of its own next to this one,
# euphoria-scenes, or wherever GALLERY says. Nobody sees a change until that is pushed.
#
# The key is in the login keychain, under "Private key for signing Euphoria scenes". Keep a copy of it somewhere safe:
# installed copies of Euphoria accept no scenes without it. It isn't the key for updates of Euphoria.
set -euo pipefail
here="${0:A:h}/.."
gallery="${GALLERY:-$here/../euphoria-scenes}"
tool() { swift run --quiet --package-path "$here/EuphoriaKit" SceneTool "$@"; }
case "${1:-}" in
  check) tool check "${2:A}" ;;
  draw) tool draw "${2:A}" "${3:A}" ;;
  add) tool add "${2:A}" "${gallery:A}" ${3:+"$3"} && tool verify "${gallery:A}" ;;
  remove) tool remove "$2" "${gallery:A}" && tool verify "${gallery:A}" ;;
  verify) tool verify "${gallery:A}" ;;
  key) tool key ;;
  *) sed -n '2,/^set/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 1 ;;
esac
