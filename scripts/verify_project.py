"""Portable structural validation. This does NOT compile Swift or replace native tests."""
import json
import pathlib
import plistlib
import re
import sys
import xml.etree.ElementTree as ET

ROOT = pathlib.Path(__file__).resolve().parents[1]


def verify():
    project = (ROOT / "Latch.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
    sources = list((ROOT / "Latch").rglob("*.swift")) + list((ROOT / "LatchTests").rglob("*.swift")) + list((ROOT / "LatchUITests").rglob("*.swift"))
    assert sources, "No Swift sources"
    for source in sources:
        path = source.relative_to(ROOT).as_posix()
        assert 'path = "%s";' % path in project, "Missing source reference: " + path
        assert source.read_text(encoding="utf-8").strip(), "Empty source: " + path
    definitions = re.findall(r"^\s*([A-F0-9]{24}) = \{", project, re.M)
    assert len(definitions) == len(set(definitions)), "Duplicate project object IDs"
    references = set(re.findall(r"\b[A-F0-9]{24}\b", project))
    assert references == set(definitions), "Unresolved Xcode object references"
    for path in re.findall(r'path = "([^"\n]+)"; sourceTree = SOURCE_ROOT;', project):
        assert (ROOT / path).exists(), "Missing project file: " + path
    for filename in ["Info.plist", "Latch.entitlements", "PrivacyInfo.xcprivacy"]:
        with (ROOT / "Latch" / filename).open("rb") as file:
            data = plistlib.load(file)
        assert isinstance(data, dict), filename
    with (ROOT / "Latch/Info.plist").open("rb") as file:
        info = plistlib.load(file)
    assert info["NFCReaderUsageDescription"]
    assert info["NSCameraUsageDescription"]
    assert not info["UIFileSharingEnabled"]
    with (ROOT / "Latch/Latch.entitlements").open("rb") as file:
        entitlements = plistlib.load(file)
    assert entitlements["com.apple.developer.nfc.readersession.formats"] == ["NDEF"]
    assert entitlements["com.apple.developer.icloud-services"] == ["CloudKit"]
    scheme = ET.parse(ROOT / "Latch.xcodeproj/xcshareddata/xcschemes/Latch.xcscheme")
    assert len(scheme.findall(".//TestableReference")) == 2
    for ref in scheme.findall(".//BuildableReference"):
        assert ref.attrib["BlueprintIdentifier"] in references
    ET.parse(ROOT / "Latch.xcodeproj/project.xcworkspace/contents.xcworkspacedata")
    for path in (ROOT / "Latch/Assets.xcassets").rglob("Contents.json"):
        content = json.loads(path.read_text(encoding="utf-8"))
        for image in content.get("images", []):
            if "filename" in image:
                assert (path.parent / image["filename"]).is_file(), "Missing asset: " + image["filename"]
    assert len(re.findall(r"@main\b", "\n".join(p.read_text(encoding="utf-8") for p in sources))) == 1
    assert "PBXTargetDependency" in project
    assert 'TARGETED_DEVICE_FAMILY = "1"' in project
    assert "privateCloudDatabase" in (ROOT / "Latch/Services/CloudBackup.swift").read_text(encoding="utf-8")
    print("PASS: %d Swift source references, %d Xcode objects, scheme, plists, entitlements, assets" % (len(sources), len(definitions)))
    print("Not run: Swift compilation, XCTest, Simulator, NFC, Keychain, iCloud, or visual verification.")


if __name__ == "__main__":
    try:
        verify()
    except (AssertionError, OSError, ValueError) as error:
        print("FAIL:", error, file=sys.stderr)
        sys.exit(1)
