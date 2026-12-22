#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/sdk.sh
mkdir -p build
out="${DARLING_OUTPUT:-$PWD/build}"
mkdir -p "$out"
bundle="$out/02 · Darling.app"
stage="$(mktemp -d "$PWD/build/.stage-XXXXXX")"
work="$stage/02 · Darling.app"
mkdir -p "$work/Contents/MacOS" "$work/Contents/Resources"
sources=(Sources/*/*.swift)
if [[ -s Sources/ScheduleDraft/ScheduleDraftButton.swift ]]; then opts+=(-D DRAFT);fi
swiftc "${opts[@]}" -O -whole-module-optimization "${sources[@]}" -lsqlite3 -framework Security -o "$work/Contents/MacOS/Darling"
cp Resources/Info.plist "$work/Contents/Info.plist"
cp Art/Style-Study-01/B-anime.png "$work/Contents/Resources/"
if [[ -s Resources/Darling.icns ]]; then cp Resources/Darling.icns "$work/Contents/Resources/";fi
plutil -lint "$work/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$work"
codesign --verify --strict --deep "$work"
if [[ -e "$bundle" ]]; then
  mv "$bundle" "$stage/previous.app"
fi
mv "$work" "$bundle"
if [[ ! -e "$stage/previous.app" ]]; then rmdir "$stage";fi
echo "$bundle"
