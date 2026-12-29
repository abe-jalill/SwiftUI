"""Choose a real available iPhone Simulator from the installed Xcode runtime list."""
import json
import subprocess
import sys

data = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "--json"]))
candidates = [device for runtime, devices in data["devices"].items() if ".iOS-" in runtime
              for device in devices if device.get("isAvailable") and device["name"].startswith("iPhone")]
if not candidates:
    print("No available iPhone Simulator runtime. Install one for the selected Xcode image.", file=sys.stderr)
    sys.exit(1)
device = sorted(candidates, key=lambda value: (value.get("state") != "Booted", value["name"]))[0]
print("platform=iOS Simulator,id=" + device["udid"])
