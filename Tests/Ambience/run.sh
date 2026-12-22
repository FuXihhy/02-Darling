#!/bin/bash
set -eo pipefail
cd "$(dirname "$0")/../.."
sdk="$SDKROOT"
if [[ -z "$sdk" ]]; then
  sdk="$(xcrun --sdk macosx --show-sdk-path)"
  matched="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
  if [[ -d "$matched" ]] && swiftc -version | grep -q 'Swift version 6.3'; then
    sdk="$matched"
  fi
fi
tmp="$(mktemp -d /tmp/darling-ambience.XXXXXX)"
trap 'if [[ -f "$tmp/check" ]]; then rm "$tmp/check"; fi; rmdir "$tmp"' EXIT
extra=(Tests/Ambience/AmbienceChecks.swift)
if [[ "$1" == "--flows" ]]; then
  extra=(Sources/Jobs/*.swift Sources/Planner/CalendarControls.swift Tests/LocalMouse.swift Tests/Ambience/ToolFlows.swift -lsqlite3)
fi
swiftc -swift-version 5 -sdk "$sdk" -target "$(uname -m)-apple-macosx14.0" \
  -parse-as-library -O -warnings-as-errors Sources/Ambience/*.swift "${extra[@]}" -o "$tmp/check"
"$tmp/check" "$@"
