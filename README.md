# Orbit

A personal audio studio for iPhone, iPad, and Mac Catalyst. Built with SwiftUI for iOS 17 and later, with a shared silver, ink, and cobalt interface.

## Features

- **Thought desk:** typed or recorded thoughts organized into Ideas, Now, and Later, with local storage and playback.
- **Head controls:** compatible AirPods motion selects a pocket; a deliberate nod replays its latest thought. Adjustable 6–30° turn threshold, calibration, live readings, and direction controls. Gestures never start recording.
- **Drift:** offline brown noise, rain, and ocean focus sessions with a finite duration, headphone routing checks, and a three-second sound test.
- **Song Sprint:** select a playlist from your Music library and queue 3, 5, or 8 songs. Playlists remain unchanged. Keep Orbit open during the sprint; streaming needs a working Music account and connection.
- **Parallel You:** an optional OpenAI request turns a typed thought into a possibility, a small action, and a skeptical check.
- **Venture Lab:** optional AI business experiments, a founder/buyer rehearsal, a seven-day test, saved evidence, history, and exports. Suggestions are untested hypotheses, with no income guarantees.

## Build and run

Use Xcode compatible with your Mac's installed macOS; see [Apple's requirements](https://developer.apple.com/xcode/system-requirements). This repository includes the generated Xcode project and all required sound and icon assets.

1. Open `Orbit.xcodeproj` in Xcode and select the **Orbit** scheme.
2. Under the Orbit target's **Signing & Capabilities**, select your development team and automatic signing. Change the bundle identifier if needed for your account.
3. Choose **My Mac (Mac Catalyst)**, an iPhone simulator, or your connected iPhone as the destination, then Run.

Physical iPhone installation requires Apple-account signing, a provisioning profile, a trusted device, and Developer Mode when requested. An unsigned archive is not installable.

To compile without signing:

```sh
xcodebuild -project Orbit.xcodeproj -scheme Orbit -configuration Debug -destination 'platform=macOS,variant=Mac Catalyst' -derivedDataPath work/build-mac CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Orbit.xcodeproj -scheme Orbit -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath work/build-simulator CODE_SIGNING_ALLOWED=NO build
```

The reproducible project definition is `project.yml`. After changing it, regenerate with XcodeGen 2.40 or later:

```sh
xcodegen generate
```

## First use

- Connect and wear compatible AirPods, face forward, then explicitly enable head controls. The default turn angle is 12°. Use the sliders button on Thought desk for sensitivity, recentering, and diagnostics.
- In Drift, select headphones as the audio output, set the volume, and use **Test headphone sound · 3 seconds** before starting a session.
- In Music, choose **Connect Apple Music**, allow library access, and select a playlist. If the library is empty, add or sync a playlist in Music and refresh Orbit. Library access uses MediaPlayer and does not require a MusicKit token service.
- AI is optional. Enter your own OpenAI API key in the app's private key field. API usage is billed separately from a ChatGPT subscription.

## Data

Thoughts, recordings, and Venture Lab history/evidence are stored locally. The API key is stored in the device's Keychain. Only explicit AI requests send the selected text or the Lab's profile and constraints to OpenAI; audio recordings and the music library are not uploaded. Requests use `store: false`, which does not promise zero server retention. There is no automatic Mac/iPhone sync.

## Tests and current status

Version **1.3.0 (build 4)** compiles for signed Mac Catalyst, the iPhone simulator, and an unsigned iPhone Release archive. Head-gesture, Music, and bundled-audio regression checks pass. Simulator UI checks cover navigation, note persistence, Drift's headphone gate/sound-test control, saved sensitivity, and AI setup/keyboard flows. See [Tests/README.md](Tests/README.md) for reproducible commands and the distinction between offline checks and actual device validation.

The simulator cannot verify actual AirPods direction, physical audio routing, subscribed Music playback, or live AI responses. Those checks require the corresponding device/account. No paid AI request was used in automated testing.

## Asset generation

The assets are committed and need no generation step to build. The original procedural generators are included for reproducibility. Run from the repository root; they write to the ignored `work/generated` folder by default:

```sh
python3 Scripts/generate_audio.py
xcrun swift Scripts/generate_icon.swift
```

Pass an output directory to the audio generator or an output PNG path to the icon generator to choose another location. Review generated files before replacing the committed assets.
