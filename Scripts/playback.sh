#!/bin/bash
# Record a deterministic, silent gallery pass. Never launch the desktop companion.
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/sdk.sh
out=build/motion-qa
mkdir -p "$out"
scratch=$(mktemp -d "$out/playback.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
src="${MOTION_SOURCES:-Sources/Desktop}"
shopt -s nullglob
sources=("$src"/{Illustration,Performance,Gestures}.swift "$src"/Motion*.swift "$src"/Rig*.swift)
shasum -a 256 "${sources[@]}" Art/Style-Study-01/B-anime.png Tests/Playback.swift >"$scratch/inputs.txt"
swiftc "${opts[@]}" -O "${sources[@]}" Tests/Playback.swift -o "$scratch/playback"
if [[ "${1:-}" == "--flight" ]]; then
  "$scratch/playback" "$scratch/flight.mp4" --flight | tee "$scratch/flight.txt"
  mv "$scratch"/flight.{mp4,txt} "$out/"
  mv "$scratch/inputs.txt" "$out/flight-inputs.txt"
  exit 0
fi
if [[ "${1:-}" == "--daily" ]]; then
  for mode in daily switches; do
    "$scratch/playback" "$scratch/$mode.mp4" "--$mode" | tee "$scratch/$mode.txt"
    mv "$scratch/$mode.mp4" "$out/$mode.mp4"
    mv "$scratch/$mode.txt" "$out/$mode.txt"
  done
  mv "$scratch/inputs.txt" "$out/daily-inputs.txt"
  exit 0
fi
if [[ "${1:-}" == "--nap" || "${1:-}" == "--wake" ]]; then
  "$scratch/playback" "$scratch/nap.mp4" --nap | tee "$scratch/nap.txt"
  mv "$scratch/nap.mp4" "$out/nap.mp4"
  mv "$scratch/nap.txt" "$out/nap.txt"
  cp "$scratch/inputs.txt" "$out/nap-inputs.txt"
  if [[ "$1" == "--nap" ]]; then exit 0; fi
fi
if [[ "${1:-}" == "--scenes" || "${1:-}" == "--wake" ]]; then
  "$scratch/playback" "$scratch/scenes.mp4" --scenes | tee "$scratch/scenes.txt"
  mv "$scratch/scenes.mp4" "$out/scenes.mp4"
  mv "$scratch/scenes.txt" "$out/scenes.txt"
  if [[ "$1" == "--scenes" ]]; then
    mv "$scratch/inputs.txt" "$out/scenes-inputs.txt"
    exit 0
  fi
fi
if [[ "${1:-}" == "--pat" ]]; then
  "$scratch/playback" "$scratch/pat.mp4" --pat | tee "$scratch/pat.txt"
  mv "$scratch/pat.mp4" "$out/pat.mp4"
  mv "$scratch/pat.txt" "$out/pat.txt"
  mv "$scratch/inputs.txt" "$out/pat-inputs.txt"
  exit 0
fi
"$scratch/playback" "$scratch/preview.mp4" | tee "$scratch/preview.txt"
mv "$scratch/preview.mp4" "$out/preview.mp4"
mv "$scratch/preview.txt" "$out/preview.txt"
mv "$scratch/inputs.txt" "$out/preview-inputs.txt"
echo "$out/preview.mp4"
if [[ "${1:-}" == "--wake" ]]; then
  "$scratch/playback" "$scratch/wake.mp4" --wake | tee "$scratch/wake.txt"
  mv "$scratch/wake.mp4" "$out/wake.mp4"
  mv "$scratch/wake.txt" "$out/wake.txt"
  echo "$out/wake.mp4"
  "$scratch/playback" "$scratch/carry.mp4" --carry | tee "$scratch/carry.txt"
  mv "$scratch/carry.mp4" "$out/carry.mp4"
  mv "$scratch/carry.txt" "$out/carry.txt"
  echo "$out/carry.mp4"
fi
