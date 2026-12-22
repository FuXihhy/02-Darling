#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/sdk.sh
mkdir -p build Preview
swiftc "${opts[@]}" Sources/Desktop/{Illustration,Performance,Gestures}.swift Sources/Desktop/Motion*.swift Sources/Desktop/Rig*.swift Tests/CarryCheck.swift -o build/carry-check
build/carry-check
