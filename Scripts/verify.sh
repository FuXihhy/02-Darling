#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/sdk.sh
mkdir -p build Preview
Scripts/integration.sh
Scripts/chat-check.sh
Scripts/cargo-check.sh
Scripts/art-check.sh
Scripts/carry-check.sh
Scripts/motion-qa.sh --sizes --metrics --strict
Tests/Planner/check.sh --interact
Tests/Notes/check.sh
Tests/Jobs/run.sh --ui-test
Tests/ScheduleDraft/run.sh --ui-test
Tests/Ambience/run.sh --ui
Tests/Ambience/run.sh --flows
Scripts/user-flows.sh
