#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
source Scripts/sdk.sh
mkdir -p build/notes
swiftc "${opts[@]}" Sources/Planner/{PlannerNotes,PlannerPanels,PlannerStore,CalendarControls}.swift Tests/LocalMouse.swift Tests/Notes/Flow.swift -o build/notes/flow
build/notes/flow "$@"
