#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
source Scripts/sdk.sh
scratch=$(mktemp -d "Tests/Planner/.build.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
swiftc "${opts[@]}" Sources/Jobs/AntigravityApp.swift Sources/Planner/{Calendar*,Planner*,NoteTextEditor}.swift Tests/LocalMouse.swift Tests/Planner/{Tests,ReminderChecks,ReminderUI,PagingChecks,DayMarkerChecks,EditorChecks}.swift -o "$scratch/suite"
"$scratch/suite" "$@"
