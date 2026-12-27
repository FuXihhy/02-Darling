#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
source Scripts/sdk.sh
folder="$(mktemp -d "${TMPDIR:-/tmp}/DarlingJobTest.XXXXXXXX")"
trap 'rm -f "$folder/jobs"; rmdir "$folder"' EXIT
swiftc "${opts[@]}" -D QA Sources/Jobs/*.swift Sources/Planner/CalendarControls.swift Tests/LocalMouse.swift Tests/Jobs/{JobTests,AntigravityTests,CodexFamilyTests}.swift -lsqlite3 -o "$folder/jobs"
"$folder/jobs" "$@"
