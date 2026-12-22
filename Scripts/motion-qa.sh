#!/bin/bash
# Inspect only the renderer and its local input art, with no application delegate.
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/sdk.sh
# Scripts/motion-qa.sh [label] [--sizes] [--strict] [--metrics | --details]
# --sizes adds 120/242/520 point checks at both 1× and 2×.
# --strict fails on empty, clipped, frozen, unjoined, or non-alternating samples.
# --metrics skips PNGs. --details also saves full-size frames for tracing the joins.
dest=current
if [[ $# -gt 0 && "$1" != --* ]]; then dest=$1; shift; fi
for flag in "$@"; do
  case "$flag" in
    --sizes|--strict|--metrics|--details) ;;
    *) echo "Unrecognized motion check option $flag" >&2; exit 2 ;;
  esac
done
[[ "$dest" =~ ^[a-zA-Z0-9_-]+$ ]] || { echo 'Choose a label using letters, digits, - or _.' >&2; exit 2; }
src="${MOTION_SOURCES:-Sources/Desktop}"
out="build/motion-qa/$dest"
mkdir -p "$out"
shopt -s nullglob
sources=("$src"/{Illustration,Performance,Gestures}.swift "$src"/Motion*.swift "$src"/Rig*.swift)
shasum -a 256 "${sources[@]}" Art/Style-Study-01/B-anime.png Tests/MotionQA.swift >"$out/inputs.txt"
swiftc "${opts[@]}" -O "${sources[@]}" Tests/MotionQA.swift -o "$out/inspect"
"$out/inspect" "$out" "$@" | tee "$out/summary.txt"
