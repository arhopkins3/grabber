# Sourced by the other scripts.
# From the macOS 27 SDK on, SwiftUI's @State needs a compiler plugin that only ships with
# Xcode. Without Xcode, build against the newest earlier SDK instead.
if [[ "$(xcode-select -p)" == *CommandLineTools* && -z "${SDKROOT:-}" ]]; then
  sdk=$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX{15,26}*.sdk 2>/dev/null | sort -V | tail -1 || true)
  [ -n "$sdk" ] && export SDKROOT="$sdk"
fi
