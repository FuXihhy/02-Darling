#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/sdk.sh
mkdir -p build/drop-qa
swiftc "${opts[@]}" -whole-module-optimization -Onone -num-threads 2 -D DRAFT -D QA Sources/*/*.swift Tests/LocalMouse.swift Tests/Cargo*Checks.swift Tests/TodoChecks.swift Tests/AgendaChecks.swift Tests/WishChecks.swift -lsqlite3 -framework Security -o build/drop-qa/check
build/drop-qa/check
