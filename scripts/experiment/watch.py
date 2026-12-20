#!/usr/bin/python3
"""Run a command, then time how long the menu bar strip (left of the clock) takes to change.

usage: watch.py <seconds to wait> <command...>
"""
import hashlib
import subprocess
import sys
import time

STRIP = "700,0,1050,30"  # x,y,w,h: ends before the clock, which changes every minute


def strip_hash():
    subprocess.run(["screencapture", "-x", "-R", STRIP, "/tmp/mm-strip.png"], check=True)
    with open("/tmp/mm-strip.png", "rb") as f:
        return hashlib.md5(f.read()).hexdigest()


limit = float(sys.argv[1])
before = strip_hash()
start = time.time()
subprocess.run(sys.argv[2:], check=True)
print(f"command took {time.time() - start:.2f}s")
done = time.time()
while time.time() - done < limit:
    if strip_hash() != before:
        first = time.time() - done
        # Keep watching until the strip holds still for half a second (the animation is over).
        last, last_change = strip_hash(), time.time()
        while time.time() - last_change < 0.5:
            now = strip_hash()
            if now != last:
                last, last_change = now, time.time()
        print(f"menu bar started changing after {first:.2f}s, settled after {last_change - done:.2f}s")
        sys.exit(0)
    time.sleep(0.02)
print(f"menu bar did NOT change within {limit:.0f}s")
