#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/sdk.sh
case "${1:-}" in
  ""|--check) ;;
  *) echo "Usage: Scripts/build.sh [--check]" >&2; exit 2 ;;
esac
out="${DARLING_OUTPUT:-$PWD/build}"
mkdir -p "$out"
out="$(cd "$out" && pwd -P)"
bundle="$out/02 · Darling.app"

check_destination() {
  if [[ -L "$bundle" ]]; then echo "Refusing a symlink at $bundle" >&2; return 1; fi
  [[ -e "$bundle" ]] || return 0
  local id expected processes executable
  id=$(plutil -extract CFBundleIdentifier raw -o - "$bundle/Contents/Info.plist")
  expected=$(plutil -extract CFBundleIdentifier raw -o - Resources/Info.plist)
  if [[ -z "$expected" || "$id" != "$expected" ]]; then
    echo "Unexpected bundle identifier at $bundle" >&2
    return 1
  fi
  # Match the executable itself, including /var vs /private/var aliases.
  processes=$(ps -axww -o comm=)
  while IFS= read -r executable; do
    if [[ "$executable" == */Darling && "$executable" -ef "$bundle/Contents/MacOS/Darling" ]]; then
      echo "正在运行的 02 保持原样。请先正常退出，或使用 Scripts/build.sh --check 单独验证构建。" >&2
      return 1
    fi
  done <<<"$processes"
}
if [[ "${1:-}" != --check ]]; then check_destination; fi
# Stage beside the target so renames stay on one volume. Never leave a
# launchable previous.app in an archive, release clone or hidden build folder.
stage="$(mktemp -d "$out/.stage-XXXXXX")"
work="$stage/02 · Darling.app"
previous="$stage/previous"
committed=false
cleanup() {
  if [[ "$committed" != true && -e "$previous" ]]; then
    if [[ ! -e "$work" && -e "$bundle" ]]; then mv "$bundle" "$work"; fi
    if [[ -e "$bundle" || -L "$bundle" ]] || ! mv "$previous" "$bundle"; then
      echo "Could not restore the original bundle. Kept it at $previous" >&2
      return 1
    fi
  fi
  rm -r -- "$stage"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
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
if [[ "${1:-}" == --check ]]; then echo "Verified temporary build."; exit 0; fi
check_destination
if [[ -e "$bundle" ]]; then
  mv "$bundle" "$previous"
fi
mv "$work" "$bundle"
codesign --verify --strict --deep "$bundle"
committed=true
echo "$bundle"
