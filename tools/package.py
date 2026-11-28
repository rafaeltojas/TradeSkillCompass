"""Build the installable ZIP from the addon manifest. Requires Python 3."""
import argparse
import hashlib
from pathlib import Path
import re
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parent.parent
ADDON = "TradeSkillCompass"

def package(destination):
    folder = ROOT / ADDON
    manifest = f"{ADDON}.toc"
    toc = (folder / manifest).read_text(encoding="utf-8")
    version = re.search(r"^## Version: (\d+\.\d+\.\d+)$", toc, re.MULTILINE).group(1)
    modules = [line.strip() for line in toc.splitlines() if line.strip() and not line.startswith("#")]
    files = [manifest, "README.md", "CompassIcon.tga", "LICENSE-ProfessionDB.txt", *modules]
    if len(files) != len(set(files)) or any(Path(name).name != name for name in files):
        raise ValueError("Unexpected or duplicate addon file in the manifest")
    destination.mkdir(parents=True, exist_ok=True)
    target = destination / f"{ADDON}-{version}.zip"
    with ZipFile(target, "w") as archive:
        for name in sorted(files):
            source = folder / name
            data = source.read_bytes() if name.endswith(".tga") else source.read_text(encoding="utf-8").encode("utf-8")
            entry = ZipInfo(f"{ADDON}/{name}", (2020, 1, 1, 0, 0, 0))
            entry.create_system = 3
            entry.external_attr = 0o100644 << 16
            archive.writestr(entry, data, compress_type=ZIP_DEFLATED, compresslevel=9)
    with ZipFile(target) as archive:
        if archive.testzip() or len(archive.namelist()) != len(files):
            raise ValueError("Invalid release archive")
    print(f"{target.name}  SHA-256 {hashlib.sha256(target.read_bytes()).hexdigest()}")
    return target

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=ROOT / "dist")
    package(parser.parse_args().out)
