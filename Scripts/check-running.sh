#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/sdk.sh
bundle="build/02 · Darling.app"
codesign --verify --deep --strict --verbose=2 "$bundle"
codesign -dv -r- "$bundle" 2>&1
cmp "$bundle/Contents/Resources/B-anime.png" Art/Style-Study-01/B-anime.png
shasum -a 256 "$bundle/Contents/Resources/B-anime.png"
swift -sdk "$sdk" Tests/RunningPreview.swift
