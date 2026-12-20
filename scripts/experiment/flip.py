#!/usr/bin/python3
"""Flip one app's "Allow in Menu Bar" switch and time how fast the menu bar reacts.

usage: flip.py <bundle id> <on|off> [file|defaults]
Watches a strip of the menu bar (left of the clock) by screenshot hash.
"""
import hashlib
import os
import plistlib
import subprocess
import sys
import time

PLIST = os.path.expanduser(
    "~/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/"
    "group.com.apple.controlcenter.plist"
)
STRIP = "700,0,1050,30"  # x,y,w,h: ends before the clock, which changes every minute


def strip_hash():
    path = "/tmp/mm-strip.png"
    subprocess.run(["screencapture", "-x", "-R", STRIP, path], check=True)
    with open(path, "rb") as f:
        return hashlib.md5(f.read()).hexdigest()


def main():
    bundle, want = sys.argv[1], sys.argv[2] == "on"
    how = sys.argv[3] if len(sys.argv) > 3 else "defaults"

    with open(PLIST, "rb") as f:
        outer = plistlib.load(f)
    tracked = plistlib.loads(outer["trackedApplications"])  # flat [key, value, key, value, ...]
    for key, value in zip(tracked[0::2], tracked[1::2]):
        if key.get("bundle", {}).get("_0") == bundle:
            print("was isAllowed =", value["isAllowed"])
            value["isAllowed"] = want
            break
    else:
        sys.exit(f"{bundle} is not in trackedApplications")

    data = plistlib.dumps(tracked, fmt=plistlib.FMT_BINARY)
    before = strip_hash()
    start = time.time()
    if how == "file":
        outer["trackedApplications"] = data
        with open(PLIST, "wb") as f:
            plistlib.dump(outer, f, fmt=plistlib.FMT_BINARY)
    else:
        subprocess.run(["defaults", "write", PLIST, "trackedApplications", "-data", data.hex()], check=True)
    print(f"wrote via {how} in {time.time() - start:.2f}s")

    while time.time() - start < 15:
        if strip_hash() != before:
            print(f"menu bar changed after {time.time() - start:.2f}s")
            return
        time.sleep(0.05)
    print("menu bar did NOT change within 15s")


main()
