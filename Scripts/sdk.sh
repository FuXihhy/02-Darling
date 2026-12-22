sdk="${SDKROOT:-$(xcrun --show-sdk-path)}"
if [[ -z "${SDKROOT:-}" && -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]] && xcrun swiftc -version | grep -q 'Swift version 6.3'; then sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk; fi
export SDKROOT="$sdk"
opts=(-swift-version 5 -sdk "$sdk" -target "$(uname -m)-apple-macosx14.0" -parse-as-library)
