#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/sdk.sh
mkdir -p build Preview
swiftc "${opts[@]}" -whole-module-optimization -Onone -num-threads 2 -D DRAFT -D QA Sources/*/*.swift Tests/LocalMouse.swift Tests/LoginItemChecks.swift Tests/HoverChecks.swift Tests/OrbitChecks.swift Tests/FlightChecks.swift Tests/BoardingChecks.swift Tests/MemoryChecks.swift Tests/CompanionChecks.swift Tests/CheckApp.swift -lsqlite3 -framework Security -o build/darling-qa
build/darling-qa
