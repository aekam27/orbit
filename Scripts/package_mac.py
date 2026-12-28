#!/usr/bin/env python3
"""Build a self-contained Apple silicon download without a signing account."""

from hashlib import sha256
from pathlib import Path
import os
import plistlib
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[1]
PRODUCT = "app.orbit.thoughtdesk.portable"


def run(*args):
    subprocess.run(args, cwd=ROOT, check=True)


def verify(app):
    run("codesign", "--verify", "--deep", "--strict", app)
    if list(app.rglob("*.provisionprofile")) or list(app.rglob("*.mobileprovision")):
        raise RuntimeError("Personal provisioning profile in public app")
    run(app / "Contents/MacOS/Orbit", "--self-test")


def build(destination):
    destination.mkdir(parents=True, exist_ok=True)
    derived = ROOT / "work/portable"
    run("xcodebuild", "-quiet", "-project", "Orbit.xcodeproj", "-scheme", "Orbit",
        "-configuration", "Release", "-destination", "platform=macOS,variant=Mac Catalyst,arch=arm64",
        "-derivedDataPath", derived, "-jobs", "3", "ARCHS=arm64", "ONLY_ACTIVE_ARCH=YES",
        "CODE_SIGNING_ALLOWED=NO", f"PRODUCT_BUNDLE_IDENTIFIER={PRODUCT}",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) ORBIT_PORTABLE", "build")
    built = derived / "Build/Products/Release-maccatalyst/Orbit.app"
    info = plistlib.loads((built / "Contents/Info.plist").read_bytes())
    if info["CFBundleIdentifier"] != PRODUCT:
        raise RuntimeError("Unexpected public bundle identifier")
    version = info["CFBundleShortVersionString"]
    name = f"Orbit-{version}-macOS-arm64.dmg"
    with tempfile.TemporaryDirectory(prefix="orbit-", dir=destination) as temp:
        root = Path(temp)
        stage = root / "stage"
        stage.mkdir()
        app = stage / "Orbit.app"
        run("ditto", "--norsrc", "--noextattr", "--noacl", built, app)
        # Xcode's build action leaves debug symbol paths in the executable.
        executable = app / "Contents/MacOS/Orbit"
        run("xcrun", "strip", "-S", "-x", executable)
        if os.fsencode(ROOT) in executable.read_bytes():
            raise RuntimeError("Local build paths in release executable")
        # Keep the sandbox, microphone and outgoing network entitlements.
        # Ad-hoc builds cannot claim a developer team's Keychain group.
        entitlements = plistlib.loads((ROOT / "Sources/Orbit.entitlements").read_bytes())
        entitlements.pop("keychain-access-groups")
        policy = root / "portable.plist"
        policy.write_bytes(plistlib.dumps(entitlements))
        run("codesign", "--force", "--sign", "-", "--timestamp=none", "--entitlements", policy, app)
        verify(app)
        (stage / "Applications").symlink_to("/Applications")
        dmg = root / name
        run("hdiutil", "create", "-volname", "Orbit " + version, "-srcfolder", stage,
            "-fs", "HFS+", "-format", "UDZO", dmg)
        run("hdiutil", "verify", dmg)
        mount = root / "volume"
        mount.mkdir()
        run("hdiutil", "attach", "-nobrowse", "-readonly", "-mountpoint", mount, dmg)
        copy = root / "installed/Orbit.app"
        try:
            run("ditto", mount / "Orbit.app", copy)
        finally:
            run("hdiutil", "detach", mount)
        verify(copy)
        checksum = sha256(dmg.read_bytes()).hexdigest()
        os.replace(dmg, destination / name)
        (destination / (name + ".sha256")).write_text(f"{checksum}  {name}\n")
        print(destination / name, flush=True)


if __name__ == "__main__":
    if len(sys.argv) > 2:
        sys.exit("Usage: python3 Scripts/package_mac.py [output-directory]")
    build(Path(sys.argv[1]).resolve() if len(sys.argv) == 2 else ROOT / "work/dist")
