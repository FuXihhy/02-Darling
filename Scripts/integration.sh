#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/sdk.sh
mkdir -p build Preview
swiftc "${opts[@]}" -D DRAFT -D QA Sources/*/*.swift Tests/LocalMouse.swift Tests/LoginItemChecks.swift Tests/HoverChecks.swift Tests/CheckApp.swift -lsqlite3 -framework Security -o build/darling-qa
build/darling-qa
