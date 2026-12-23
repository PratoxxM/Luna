#!/usr/bin/env python3
"""Pick a simulator device type for screenshots from `xcrun simctl list -j` on stdin.

Usage: pick_ios_simulator.py iphone|ipad
Prints "<device type id>|<runtime id>|<name>" for the first match on the newest iOS runtime.
"""

import json
import re
import sys

PREFERRED = {
    # iPhone 16, 15 Pro and 15 are the 393x852 pt sizes; the rest are the closest stand-ins.
    "iphone": [r"iPhone 16", r"iPhone 15 Pro", r"iPhone 15", r"iPhone 16 Pro", r"iPhone 17", r"iPhone \d+", r"iPhone .+"],
    "ipad": [r"iPad Air 11-inch.*", r"iPad Pro 11-inch.*", r"iPad Air.*", r"iPad .+"],
}


def numbers(text):
    return tuple(int(part) for part in re.findall(r"\d+", text))


def pick(listing, family):
    runtimes = [
        runtime
        for runtime in listing.get("runtimes", [])
        if runtime.get("isAvailable") and ".SimRuntime.iOS-" in runtime.get("identifier", "")
    ]
    runtimes.sort(key=lambda runtime: numbers(runtime.get("version", "")), reverse=True)
    known = {device["identifier"]: device["name"] for device in listing.get("devicetypes", [])}
    for runtime in runtimes:
        supported = runtime.get("supportedDeviceTypes")
        ids = [device["identifier"] for device in supported] if supported else list(known)
        names = sorted(((known[i], i) for i in ids if i in known), key=lambda item: numbers(item[0]), reverse=True)
        for pattern in PREFERRED[family]:
            for name, identifier in names:
                if re.fullmatch(pattern, name):
                    return identifier, runtime["identifier"], name
    return None


def main():
    if len(sys.argv) != 2 or sys.argv[1] not in PREFERRED:
        sys.exit(__doc__)
    choice = pick(json.load(sys.stdin), sys.argv[1])
    if choice is None:
        sys.exit(f"No {sys.argv[1]} simulator is available on this runner")
    print("|".join(choice))


if __name__ == "__main__":
    main()
