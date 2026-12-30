#!/bin/zsh
set -eu
cd "${0:A:h}/../.."
folder="$(mktemp -d "${TMPDIR:-/tmp}/DarlingDraftTest.XXXXXXXX")"
trap 'rm -f "$folder/draft"; rmdir "$folder"' EXIT
sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
if [[ ! -d "$sdk" ]]; then sdk="$(xcrun --show-sdk-path)"; fi
swiftc -swift-version 5 -sdk "$sdk" -target "$(uname -m)-apple-macosx14.0" -parse-as-library Sources/Jobs/AntigravityApp.swift Sources/Planner/{Calendar*,Planner*,NoteTextEditor}.swift Sources/ScheduleDraft/*.swift Tests/LocalMouse.swift Tests/ScheduleDraft/ScheduleTests.swift -o "$folder/draft"
"$folder/draft" "$@"
