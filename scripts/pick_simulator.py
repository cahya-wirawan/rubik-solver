#!/usr/bin/env python3
"""Print the UDID of an available iPhone simulator on the newest installed iOS runtime.

Used by the Makefile to build a default xcodebuild destination. Override with
IOS_DESTINATION=... if you want a specific device.
"""
import json
import re
import subprocess
import sys


def version_key(runtime_id):
    numbers = re.findall(r"\d+", runtime_id.rsplit(".", 1)[-1])
    return tuple(int(n) for n in numbers)


def main():
    out = subprocess.run(["xcrun", "simctl", "list", "devices", "available", "-j"],
                         capture_output=True, text=True, check=True).stdout
    devices = json.loads(out)["devices"]
    for runtime in sorted((r for r in devices if ".iOS-" in r), key=version_key, reverse=True):
        for device in devices[runtime]:
            if device["name"].startswith("iPhone"):
                print(device["udid"])
                return
    sys.exit("no available iPhone simulator; install one in Xcode > Settings > Components")


if __name__ == "__main__":
    main()
