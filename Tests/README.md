# Orbit 1.4 tests

From the repository root on a Mac with Xcode selected, run `Scripts/check.sh` to compile and execute all seven offline suites. Pass one or more built .app paths to check their audio too. The commands below run individual suites. Build products, compiler caches, and test scratch storage stay under the local `work/checks` directory.

```sh
mkdir -p work/checks/modules work/checks/tmp
```

## Head motion — 46 checks

```sh
xcrun swiftc -module-cache-path work/checks/modules -D HEAD_GESTURE_TESTS Sources/HeadMotion.swift Tests/HeadGestureTests.swift -o work/checks/head-gesture-checks
./work/checks/head-gesture-checks
```

Synthetic yaw/pitch samples exercise the 12° default, adjustable 6°–30° bounds, calibration, relaxed turns, dwell and return hysteresis, nods, wraparound, sampling intervals, interrupted samples, and invalid inputs. This does not connect to headphones or start recording. Physical direction and motion delivery still need device testing; the app's Head movement settings provide live angles, sample counts, and direction reversals for that check.

## Focus clock — 16 checks

```sh
xcrun swiftc -module-cache-path work/checks/modules Sources/SessionClock.swift Tests/SessionClockChecks.swift -o work/checks/session-clock-checks
./work/checks/session-clock-checks
```

Synthetic timestamps check countdown rounding, catching up after UI suspension, pause/resume idempotency, progress bounds, completion, reset, and backwards timestamps. The suite does not wait for real time or play audio.

## Headphone access — 16 checks

```sh
xcrun swiftc -module-cache-path work/checks/modules Sources/HeadphoneRoute.swift Tests/HeadphonePolicyChecks.swift -o work/checks/routes
./work/checks/routes
```

Fixtures check wired, empty, ambiguous and mixed routes. Approval is tied to the device and a fresh request. An old button tap cannot approve a replacement device with the same name or a reconnection with the same ID.

## Mac output classification — 13 checks

```sh
xcrun swiftc -module-cache-path work/checks/modules Sources/MacAudioRoute.swift Tests/MacAudioRouteChecks.swift -o work/checks/mac-audio-route-checks
./work/checks/mac-audio-route-checks
```

The fixtures cover Bluetooth confirmation, a speaker reporting a headphone terminal, USB headphones, explicit speaker rejection, wired jacks and virtual or aggregate outputs. The suite does not read or change the current audio output. It requires macOS and the CoreAudio framework.

## Music playback rules — 34 checks

```sh
xcrun swiftc -module-cache-path work/checks/modules -D ORBIT_MUSIC_CHECKS Sources/MusicShelf.swift Tests/MusicShelfChecks.swift -o work/checks/music-shelf-checks
./work/checks/music-shelf-checks
```

These check the first eligible song index, queue position, music-only deduplication, the supported 3/5/8-song queues, insufficient-song errors, delayed startup, playback deadlines, preparation errors, duplicate callbacks, cancellation, and late completion. They never request library access or play music. Both app editions use MPMediaLibrary and MediaPlayer for actual library access and playback; no MusicKit token service is required. Keep Orbit open for the sprint. Library authorization and subscribed streaming remain physical-device/account checks.

## Audio resources — actual bundle checks

The 1.3 packaging fix includes `brown.wav`, `rain.wav`, `ocean.wav`, and `chime.wav`. Testing the source folder alone would miss the original bug: all four WAVs existed in source but were absent from the shipped app.

Create unsigned local bundles for both platforms, then inspect them:

```sh
xcodegen generate
xcodebuild -project Orbit.xcodeproj -scheme Orbit -configuration Debug -destination 'platform=macOS,variant=Mac Catalyst' -derivedDataPath work/checks/mac CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Orbit.xcodeproj -scheme Orbit -configuration Debug -destination 'generic/platform=iOS' -derivedDataPath work/checks/ios CODE_SIGNING_ALLOWED=NO build
xcrun swift -module-cache-path work/checks/modules Tests/AudioAssetsChecks.swift Sources/Audio work/checks/mac/Build/Products/Debug-maccatalyst/Orbit.app work/checks/ios/Build/Products/Debug-iphoneos/Orbit.app
```

To check a single built Mac bundle:

```sh
xcrun swift -module-cache-path work/checks/modules Tests/AudioAssetsChecks.swift Sources/Audio work/checks/mac/Build/Products/Debug-maccatalyst/Orbit.app
```

The script requires every file to resolve through `Bundle`, match the checked source, and decode through `AVAudioFile`. It checks sample rate, channels, finite samples, 60-second soundscape / three-second cue duration, signal level, clipping headroom, silent gaps, and loop boundaries. It never activates an audio session or plays sound. Expected totals are **118 checks for source plus two app bundles**, or **76 checks for source plus one app bundle**. A missing or invalid file produces a nonzero exit status.

The app's explicit three-second sound-check button tests the selected headphone output at the current Drift volume. It pauses an active session without crediting completed minutes and stops if the output disconnects or audio is interrupted. That physical playback check is separate from the offline decoder check.

## Parallel You — 32 checks

```sh
xcrun swiftc -module-cache-path work/checks/modules Sources/ParallelYou.swift Tests/ParallelYouTests.swift -o work/checks/parallel-you-checks
./work/checks/parallel-you-checks
```

Synthetic JSON and a fake credential check structured response parsing, fragmented output, refusals, incomplete responses, field limits, HTTP error mapping, input validation, and the outgoing request contract. The suite makes no requests and never reads or writes Keychain credentials.

## Venture Lab — 117 checks

```sh
xcrun swiftc -module-cache-path work/checks/modules Sources/ParallelYou.swift Sources/VentureLab.swift Tests/VentureLabChecks.swift -o work/checks/venture-lab-checks
env TMPDIR="$PWD/work/checks/tmp" ./work/checks/venture-lab-checks
```

The suite uses isolated scratch storage and synthetic responses. It makes no network calls and does not read or modify your API key. It covers request construction, strict response validation, errors, input limits, evidence validation, corruption preservation, history migration, switching sessions, and export attribution.

## App diagnostics

The installed Mac app accepts `--self-test`. Run the executable directly to see the result and exit status. The diagnostics use a temporary thought library, a synthetic recording marker, an isolated key sentinel and the four bundled WAVs. No microphone, paid request, playback or user library is involved.

```sh
/Applications/Orbit.app/Contents/MacOS/Orbit --self-test
```

## UI tests

Use a fresh simulator with an empty library, a blank Lab brief, no API key and no headphones. The suite writes and removes test data and adjusts preferences. Run each device separately. Substitute the simulator name for your installed runtime.

```sh
xcodebuild -project Orbit.xcodeproj -scheme Orbit -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -parallel-testing-enabled NO -derivedDataPath work/ui test
```

Repeat with an iPad destination. The suite checks the five workspaces, thought creation, editing and moving across launches, deletion, the timed-session speaker gate, saved sensitivity, Help, AI setup and keyboard editing in the Lab. The no-key tests never submit a request.

## Build and device limits

The offline suites do not exercise SwiftUI, real AirPods, subscribed streaming, actual AI output quality, or a live OpenAI request. Verify those behaviors separately on the intended device and audio output. Each standalone model suite has its own `@main` entry point; compile them separately with the source files shown above rather than combining every test file in one executable.

Use an Xcode release compatible with the host macOS version; consult Apple's [supported-version table](https://developer.apple.com/xcode/system-requirements) and [downloads](https://developer.apple.com/download/applications/). The commands above produce unsigned build products, which cannot be installed on an iPhone. For physical-device testing, open **Xcode → Settings → Apple Accounts**, sign in, select the app's development team, and complete Apple's [device-signing steps](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices).
