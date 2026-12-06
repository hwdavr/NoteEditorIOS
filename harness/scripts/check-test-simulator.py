#!/usr/bin/env python3
"""Fail before an iOS test run when its simulator is not the design viewport.

The structure tests compare element frames with the 390 x 844 pt design frames, and an XCUITest cannot choose its
screen size, so they pass only on a simulator of that size. This resolves the xcodebuild destination to its
simulator(s), reads each device type's screen size from its CoreSimulator profile, and exits 1 on any other size,
before xcodebuild spends minutes building and launching.

Usage: check-test-simulator.py ["platform=iOS Simulator,name=iPhone 16e"]
Without an argument it uses $HARNESS_IOS_DESTINATION, then the adapter's default destination.
"""
import json
import os
import plistlib
import subprocess
import sys
from pathlib import Path

VIEWPORT = (390, 844)
HOW_TO_CREATE = ('xcrun simctl create "iPhone 16e" com.apple.CoreSimulator.SimDeviceType.iPhone-16e '
                 "<runtime id from `xcrun simctl list runtimes`>")


def simctl(*args):
    result = subprocess.run(["xcrun", "simctl", "list", "-j", *args], capture_output=True, text=True)
    if result.returncode:
        sys.exit(f"FAIL: `xcrun simctl list {' '.join(args)}` failed: {result.stderr.strip()}")
    return json.loads(result.stdout)


def default_destination():
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    import platform_adapter  # noqa: E402
    return platform_adapter.XCODEBUILD_DESTINATION[platform_adapter.XCODEBUILD_DESTINATION.index("-destination") + 1]


def points(bundle_path):
    profile = plistlib.loads((Path(bundle_path) / "Contents/Resources/profile.plist").read_bytes())
    scale = profile["mainScreenScale"]
    return profile["mainScreenWidth"] / scale, profile["mainScreenHeight"] / scale


def main(argv):
    destination = argv[0] if argv else os.environ.get("HARNESS_IOS_DESTINATION") or default_destination()
    fields = dict(part.split("=", 1) for part in destination.split(",") if "=" in part)
    if fields.get("platform") != "iOS Simulator" or not (fields.get("id") or fields.get("name")):
        sys.exit(f"FAIL: '{destination}' is not an iOS Simulator destination with a name or id")
    wanted = fields.get("id") or fields["name"]
    devices = [device for group in simctl("devices", "available")["devices"].values() for device in group
               if wanted in (device["udid"], device["name"])]
    if not devices:
        sys.exit(f"FAIL: no available simulator matches '{wanted}'. Create one of the design size "
                 f"({VIEWPORT[0]} x {VIEWPORT[1]} pt), for example: {HOW_TO_CREATE}")
    bundles = {t["identifier"]: t["bundlePath"] for t in simctl("devicetypes")["devicetypes"]}
    wrong = []
    for device in devices:
        bundle = bundles.get(device.get("deviceTypeIdentifier"))
        size = points(bundle) if bundle else None
        if size != VIEWPORT:
            shown = f"{size[0]:g} x {size[1]:g} pt" if size else "an unknown size"
            wrong.append(f"{device['name']} ({device['udid']}) is {shown}")
    if wrong:
        sys.exit("FAIL: the structure tests need a simulator of the design size "
                 f"({VIEWPORT[0]} x {VIEWPORT[1]} pt), but " + "; ".join(wrong) +
                 f". Use a {VIEWPORT[0]} pt device such as iPhone 16e (HARNESS_IOS_DESTINATION or -destination); to "
                 f"create it: {HOW_TO_CREATE}")
    print(f"PASS: '{wanted}' is {VIEWPORT[0]} x {VIEWPORT[1]} pt, the design viewport.")


if __name__ == "__main__":
    main(sys.argv[1:])
