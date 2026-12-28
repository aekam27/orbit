# Orbit

A personal audio studio for iPhone, iPad and Mac. Capture a thought, hear it again and set aside time to work on it.

**[Download Orbit 1.4.0 for Apple silicon](https://github.com/aekam27/orbit/releases/download/v1.4.0/Orbit-1.4.0-macOS-arm64.dmg)** · [Release and checksum](https://github.com/aekam27/orbit/releases/tag/v1.4.0) · [Verification guide](Tests/README.md)

## Install on Mac

The standalone download targets macOS 14 or later on Apple silicon. Open the disk image, drag Orbit to Applications, eject the image and open the copied app. The download is ad-hoc signed and has no Apple notarization. macOS may block it. You can also build from source using your own Apple development team.

The public edition has a separate library from the original personal build. Existing users who want to keep their library and Keychain connection should update using the same signing team and bundle identifier. Keep the old app until you have verified your data. The public app keeps an optional API key in memory until you quit.

## Five workspaces

- **Thought desk** keeps text and voice notes in Ideas, Now and Later. Use the controls below a Mac note or open its menu on iOS to edit the text, rename a recording, move it between pockets, share it or delete it. Moves preserve the original date and audio. Only the Record button starts recording.
- **Drift** plays a timed session of deep noise, soft rain or ocean tide with a finishing cue. Try the three-second sound check first. Interruptions and output changes can pause the session. Resume when you’re ready.
- **Song Sprint** queues 3, 5 or 8 unique songs from a Music playlist. Orbit shows how many songs qualify and your position in the current queue. It leaves playlists unchanged. Keep Orbit open during playback. Subscription tracks may need a connection.
- **Parallel You** turns a piece of writing into a possibility, a next step and a skeptical check.
- **Venture Lab** helps you design a seven-day experiment, rehearse a buyer conversation and record evidence. Generated ideas are hypotheses to test.

### Listening with headphones

Select your headphones as the system output. For Bluetooth, confirm the named device only if you’re wearing those headphones. Use **Check Bluetooth output** on Mac, or open Drift or Head movement settings on iPhone and iPad. Orbit asks again after an output change, disconnect or relaunch. Mixed and unsupported outputs stay blocked. This applies to Drift and hands-free playback. A deliberate tap on a thought can play it through speakers.

With compatible AirPods, face forward, enable head controls and wait for calibration. Turn and hold to select a pocket, then nod to replay its latest thought. Use Head movement settings for 6°, 12° and 30° presets, fine adjustment, live readings and direction reversal.

## Build from source

Open `Orbit.xcodeproj` in a recent Xcode with the iOS SDK. Choose the **Orbit** scheme. Select your team under Signing & Capabilities for a Mac Catalyst or physical iOS build. Choose My Mac (Mac Catalyst), an iPhone or an iPad and run. The iOS deployment target is 17.0. A physical device needs a matching development profile and may require Developer Mode. The GitHub download is for Mac only.

To build and check the public disk image on an Apple silicon Mac with Xcode selected, run the following from the repository root.

```sh
python3 Scripts/package_mac.py
cd work/dist
shasum -a 256 -c Orbit-1.4.0-macOS-arm64.dmg.sha256
```

The packaging script signs the sandboxed app locally, mounts the disk image, copies the app out, ejects the image and runs offline checks on the copy. No Apple account is needed for this build. For development, the checked-in project is generated from `project.yml`. Run `xcodegen generate` with XcodeGen 2.40 or later after changing that file or adding source files.

## Privacy

Thoughts, recordings, preferences and Lab history live on the device. There is no automatic Mac or iPhone sync. Orbit requests microphone, motion and Music access when you choose the corresponding feature. Music library access uses MediaPlayer.

The AI tools are optional. Development-signed builds keep your key in the device’s Keychain. The standalone download forgets it on quit. Only explicit generation requests send the selected text or Lab profile and constraints to OpenAI. Recordings, music and evidence notes stay out of those requests. Requests set `store: false`. This does not promise zero server retention. API usage is billed separately from ChatGPT.

## Tests and assets

Run `Scripts/check.sh` for the offline suites. See the [test guide](Tests/README.md) for UI, audio, device and packaging checks. The [release verification record](VERIFICATION.md) lists coverage and remaining hardware checks.

Icons and sounds are included. The original generators write to the ignored `work/generated` directory by default. Review their output before replacing committed assets.

```sh
python3 Scripts/generate_audio.py
xcrun swift Scripts/generate_icon.swift
```
