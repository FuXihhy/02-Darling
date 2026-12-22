#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
source Scripts/sdk.sh
swiftc "${opts[@]}" -O -whole-module-optimization Sources/Desktop/{Illustration,Performance,Gestures}.swift Sources/Desktop/Motion*.swift Sources/Desktop/Rig*.swift Tests/ArtCheck.swift -o build/art-check
build/art-check
swiftc "${opts[@]}" -O -whole-module-optimization Sources/Desktop/{Illustration,Performance,Gestures}.swift Sources/Desktop/Motion*.swift Sources/Desktop/Rig*.swift Tests/ExpressionCheck.swift -o build/expression-check
build/expression-check build/expression

for which in Turn Headset Meteor Bed Neck; do
  swiftc "${opts[@]}" -O -whole-module-optimization Sources/Desktop/{Illustration,Performance,Gestures}.swift Sources/Desktop/Motion*.swift Sources/Desktop/Rig*.swift "Tests/${which}Check.swift" -o "build/$which-check"
  "build/$which-check" "build/review/$which"
done
