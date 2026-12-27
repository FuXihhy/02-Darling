#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
source Scripts/sdk.sh
mkdir -p build/notes
swiftc "${opts[@]}" Sources/Jobs/AntigravityApp.swift Sources/Planner/{PlannerNotes,NoteTextEditor,PlannerPanels,PlannerStore,PlannerReminders,CalendarControls,CalendarDraft}.swift Tests/LocalMouse.swift Tests/Notes/{Flow,SpellCheck,ReminderChoices}.swift -o build/notes/flow
build/notes/flow "$@"
