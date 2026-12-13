"""Build the reproducible archive used by the README installation commands."""

import hashlib
from pathlib import Path
from zipfile import ZIP_STORED, ZipFile, ZipInfo


ROOT = Path(__file__).resolve().parent.parent
ASSET = ROOT / "dist" / "ameii-device-setup.zip"
FILES = (
    "hosts",
    "certs/ameii-root.crt",
    "scripts/linux.sh",
    "scripts/macos.sh",
    "scripts/unix-common.sh",
    "scripts/windows.ps1",
)


def main():
    ASSET.parent.mkdir(exist_ok=True)
    with ZipFile(ASSET, "w", compression=ZIP_STORED) as archive:
        for filename in FILES:
            entry = ZipInfo(filename)
            entry.create_system = 3
            entry.external_attr = 0o100644 << 16
            archive.writestr(entry, (ROOT / filename).read_bytes())

    print(f"{hashlib.sha256(ASSET.read_bytes()).hexdigest()}  {ASSET}")


if __name__ == "__main__":
    main()
