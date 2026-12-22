#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/sdk.sh
mkdir -p build/journey
swiftc "${opts[@]}" -D DRAFT -D QA Sources/*/*.swift Tests/LocalMouse.swift Tests/UserFlows.swift -lsqlite3 -framework Security -o build/journey/walk
build/journey/walk
