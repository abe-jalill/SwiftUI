"""Create and verify a source-only ZIP. No tooling, caches, credentials, or runtime data."""
import pathlib
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]


def main():
    paths = sorted(p for folder in ["Latch.xcodeproj", "Latch", "LatchTests", "LatchUITests"]
                   for p in (ROOT / folder).rglob("*") if p.is_file() and "xcuserdata" not in p.parts)
    archive_path = ROOT / "Latch-iOS.zip"
    with zipfile.ZipFile(archive_path, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        for path in paths:
            archive.write(path, path.relative_to(ROOT).as_posix())
    with zipfile.ZipFile(archive_path) as archive:
        assert archive.testzip() is None
        assert len(archive.namelist()) == len(paths)
        for path in paths:
            assert archive.read(path.relative_to(ROOT).as_posix()) == path.read_bytes()
        assert all(name.split("/")[0] in {"Latch.xcodeproj", "Latch", "LatchTests", "LatchUITests"} for name in archive.namelist())
    print("PASS: %s, %d source/project/resource files, byte-for-byte verified (%d bytes)" %
          (archive_path.name, len(paths), archive_path.stat().st_size))


if __name__ == "__main__":
    main()
