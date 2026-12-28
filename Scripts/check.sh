#!/bin/bash
# Six Swift suites and a route-policy suite, all offline and isolated.
set -euo pipefail
cd "$(dirname "$0")/.."
cache="$(pwd)/work/checks"
mkdir -p "$cache/modules" "$cache/tmp"
export TMPDIR="$cache/tmp"
check_suite() {
  local test="$1"
  shift
  xcrun swiftc -module-cache-path "$cache/modules" "$@" "Tests/$test.swift" -o "$cache/$test"
  "$cache/$test"
}
check_suite HeadGestureTests -D HEAD_GESTURE_TESTS Sources/HeadMotion.swift
check_suite SessionClockChecks Sources/SessionClock.swift
check_suite HeadphonePolicyChecks Sources/HeadphoneRoute.swift
check_suite MacAudioRouteChecks Sources/MacAudioRoute.swift
check_suite MusicShelfChecks -D ORBIT_MUSIC_CHECKS Sources/MusicShelf.swift
check_suite ParallelYouTests Sources/ParallelYou.swift
check_suite VentureLabChecks Sources/ParallelYou.swift Sources/VentureLab.swift
if [ "$#" -gt 0 ]; then
  xcrun swift -module-cache-path "$cache/modules" Tests/AudioAssetsChecks.swift Sources/Audio "$@"
fi
