"""Choose a real available iPhone Simulator from the installed Xcode runtime list."""
import json
import re
import subprocess
import sys

def runtime_version(name):
    match = re.search(r"iOS-(\d+)-(\d+)", name)
    return tuple(map(int, match.groups())) if match else (0, 0)

data = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "--json"]))
latest = max((runtime_version(name) for name in data["devices"]), default=(0, 0))
candidates = [device for runtime, devices in data["devices"].items() if runtime_version(runtime) == latest and latest >= (26, 0)
              for device in devices if device.get("isAvailable") and device["name"].startswith("iPhone")]
if not candidates:
    print("No available iOS 26-or-newer iPhone Simulator runtime. Install one for the selected Xcode image.", file=sys.stderr)
    sys.exit(1)
device = sorted(candidates, key=lambda value: (value.get("state") != "Booted", value["name"]))[0]
print("platform=iOS Simulator,id=" + device["udid"])
