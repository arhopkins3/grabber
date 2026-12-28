#!/bin/bash
# Runs the tests using only Apple's Command Line Tools (no Xcode needed).
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/sdk.sh
plugins="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
args=()
[ -d "$plugins" ] && args=(-Xswiftc -plugin-path -Xswiftc "$plugins")
exec swift test ${args[@]+"${args[@]}"} "$@"
