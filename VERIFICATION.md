# Orbit 1.4.0 verification

Build 5 was tested on December 28, 2026 on Apple silicon with macOS 27.2.1 and Xcode 27.0. The minimum deployment targets are macOS 14 and iOS or iPadOS 17. Older OS versions were not part of this run.

## Automated checks

| Component | Passed | Scope |
| --- | ---: | --- |
| Head motion | 46 | Calibration, threshold, nods, sample loss and direction |
| Drift clock | 16 | Pause, resume, time jumps, progress and completion |
| Headphone policy | 16 | Mixed output, stale confirmation, reconnects and same-name devices |
| Mac routing | 13 | Bluetooth, speaker terminals, wired jacks, USB and virtual devices |
| Song Sprint | 34 | Eligible tracks, queue position, preparation, cancellation and playback deadlines |
| Parallel You | 32 | Input, request construction, response decoding and failure cases |
| Venture Lab | 117 | Profiles, evidence, history, recovery and export |
| Bundled sound | 202 | Four original WAV files in source, two Mac editions, the iOS archive and the simulator bundle |

The seven logic suites total 274 checks. The audio checks independently decode the files, compare them with the originals and check duration, levels, silence and loop boundaries. No audio was played by these scripts.

## Mac app

The personal development build uses the existing app identity. The public app has a separate sandbox and keeps the optional API key in process memory. Each app passed six built-in checks covering an isolated thought library, key handling and four audio files. The library check includes a synthetic recording file, a stale edit and an intentionally damaged index. The key check uses a disposable sentinel.

The release script verifies the app signature, mounts the disk image read-only, copies Orbit to a new location and runs the copy after ejection. The public artifact contains no personal provisioning profile. Its signature is ad hoc. It has no Developer ID notarization.

While testing against a Bluetooth speaker, the Mac reported a headphone terminal. The revised app requested confirmation. Leaving the output unapproved kept both the sound check and Drift idle. The Mac check also covered navigation, key setup without a credential, the confirmation popover and reopening a synthetic thought for editing. The full edit, move and deletion sequence was exercised with the shared model and the mobile UI tests.

## Mobile checks

The Release archive targets arm64 iPhone and iPad. It is unsigned and was used for build and resource validation only. Simulator testing used fresh devices without a personal library or AI key.

All six UI scenarios passed on an iPhone 17 simulator and an iPad Pro 11-inch (M5) simulator, each running version 27.0. On iPad the UI runner uses the floating top strip and scrolls the settings sheet before tapping the 6° preset. The saved threshold was verified after relaunch. Both simulator installations passed all six built-in diagnostics.

The test runner checked the five workspace tabs, editing and moving a thought across launches, deletion, Drift timing and headphone requirements, persisted head sensitivity, Help, missing-key states and keyboard input. Xcode logged a simulator diagnostics collection warning on this host. Test results, attachments and separate app diagnostics were available.

## Remaining live checks

- Sign and install the update on the intended iPhone and iPad. Check migration and microphone recording with a short disposable note.
- With compatible headphones at a low volume, verify turn direction and calibration, nod replay, stereo placement, the sound test, locked-screen behavior, interruptions and disconnects.
- With an authorized Music library, play a complete sprint, check pause and resume, and check the end of the queue.
- No paid AI calls were made. Live responses and model availability depend on the key and account used.

See [Tests/README.md](Tests/README.md) to reproduce the checks.
