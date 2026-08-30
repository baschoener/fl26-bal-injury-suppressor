from __future__ import annotations

import hashlib
import shutil
import tempfile
import zipfile
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"
MODULE_DIR = Path("modules/FL26-BAL-Injury-Suppressor")
RELEASE_FILES = (
    Path("README.md"),
    Path("CHANGELOG.md"),
    Path("CREDITS.md"),
    Path("LICENSE"),
    Path("Install.ps1"),
    Path("Uninstall.ps1"),
    Path("VERSION.txt"),
    MODULE_DIR / "FL26-BAL-Injury-Suppressor.lua",
    MODULE_DIR / "FL26-BAL-Injury-Suppressor.ini",
)
ZIP_TIMESTAMP = (2026, 1, 1, 0, 0, 0)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def verify_source(version: str) -> None:
    missing = [str(path) for path in RELEASE_FILES if not (ROOT / path).is_file()]
    if missing:
        raise SystemExit("Missing release file(s): " + ", ".join(missing))

    required_version_markers = {
        Path("README.md"): f"**Version:** {version}",
        Path("CHANGELOG.md"): f"## {version}",
        Path("Install.ps1"): f"$releaseVersion = '{version}'",
        MODULE_DIR / "FL26-BAL-Injury-Suppressor.lua": f'local VERSION = "{version}"',
        MODULE_DIR / "FL26-BAL-Injury-Suppressor.ini": f"v{version}",
    }
    for path, marker in required_version_markers.items():
        if marker not in (ROOT / path).read_text(encoding="utf-8"):
            raise SystemExit(f"Version marker mismatch in {path}: {marker!r}")

    installer = (ROOT / "Install.ps1").read_text(encoding="utf-8")
    for name in (
        "FL26-BAL-Injury-Suppressor.lua",
        "FL26-BAL-Injury-Suppressor.ini",
    ):
        module_path = ROOT / MODULE_DIR / name
        expected = sha256(module_path).upper()
        if expected not in installer:
            raise SystemExit(
                f"Install.ps1 does not contain the current SHA-256 for {name}: {expected}"
            )


def add_file(archive: zipfile.ZipFile, source: Path, archive_name: str) -> None:
    info = zipfile.ZipInfo(archive_name, ZIP_TIMESTAMP)
    info.compress_type = zipfile.ZIP_DEFLATED
    info.external_attr = 0o100644 << 16
    archive.writestr(info, source.read_bytes(), compresslevel=9)


def main() -> int:
    version = (ROOT / "VERSION.txt").read_text(encoding="utf-8").strip()
    if not version or any(char in version for char in "\\/:"):
        raise SystemExit(f"Invalid VERSION.txt value: {version!r}")
    verify_source(version)

    folder_name = f"FL26-BAL-Injury-Suppressor-v{version}"
    DIST.mkdir(parents=True, exist_ok=True)
    zip_path = DIST / f"{folder_name}.zip"
    checksum_path = DIST / f"{folder_name}.zip.sha256"

    with tempfile.TemporaryDirectory(prefix="fl26-bis-release-") as temporary:
        stage = Path(temporary) / folder_name
        for relative in RELEASE_FILES:
            destination = stage / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(ROOT / relative, destination)

        checksum_entries = []
        for relative in sorted(RELEASE_FILES, key=lambda item: item.as_posix().lower()):
            checksum_entries.append(f"{sha256(stage / relative)}  {relative.as_posix()}")
        (stage / "SHA256SUMS.txt").write_text(
            "\n".join(checksum_entries) + "\n", encoding="utf-8", newline="\n"
        )

        if zip_path.exists():
            zip_path.unlink()
        with zipfile.ZipFile(zip_path, "w") as archive:
            staged_files = sorted(
                (path for path in stage.rglob("*") if path.is_file()),
                key=lambda item: item.relative_to(stage).as_posix().lower(),
            )
            for source in staged_files:
                relative = source.relative_to(stage).as_posix()
                add_file(archive, source, f"{folder_name}/{relative}")

    archive_hash = sha256(zip_path)
    checksum_path.write_text(
        f"{archive_hash}  {zip_path.name}\n", encoding="utf-8", newline="\n"
    )
    print(zip_path)
    print(checksum_path)
    print(f"SHA-256: {archive_hash.upper()}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
