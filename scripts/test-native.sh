#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "$#" -ne 1 ]; then
    echo "Usage: bash scripts/test-native.sh 'platform=iOS Simulator,id=SIMULATOR_UUID'" >&2
    echo "List destinations with: xcodebuild -showdestinations -project Latch.xcodeproj -scheme Latch" >&2
    exit 2
fi
xcodebuild test -project Latch.xcodeproj -scheme Latch -destination "$1" \
    -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO
