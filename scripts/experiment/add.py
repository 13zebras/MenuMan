#!/usr/bin/python3
"""Add a switched-on record for a bundle id to the Control Center app list file (direct file write).

usage: add.py <bundle id>
"""
import os
import plistlib
import sys

PLIST = os.path.expanduser(
    "~/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/"
    "group.com.apple.controlcenter.plist"
)
bundle = sys.argv[1]
location = {"bundle": {"_0": bundle}}

with open(PLIST, "rb") as f:
    outer = plistlib.load(f)
tracked = plistlib.loads(outer["trackedApplications"])  # flat [key, value, key, value, ...]
if location in tracked[0::2]:
    sys.exit(f"{bundle} already has a record")
tracked += [location, {"isAllowed": True, "location": location, "menuItemLocations": [location]}]
outer["trackedApplications"] = plistlib.dumps(tracked, fmt=plistlib.FMT_BINARY)
with open(PLIST, "wb") as f:
    plistlib.dump(outer, f, fmt=plistlib.FMT_BINARY)
print(f"added {bundle}")
