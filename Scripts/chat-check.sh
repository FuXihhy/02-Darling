#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/sdk.sh
mkdir -p build
swiftc "${opts[@]}" -whole-module-optimization -Onone -num-threads 2 -D DRAFT -D QA Sources/*/*.swift Tests/LocalMouse.swift Tests/Chat*Checks.swift -lsqlite3 -framework Security -o build/darling-chat-qa
build/darling-chat-qa
