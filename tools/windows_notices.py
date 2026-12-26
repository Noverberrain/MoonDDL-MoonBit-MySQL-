"""Add upstream notices to a MoonDDL Windows ZIP without rebuilding the CLI."""
import argparse
from hashlib import sha256
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

ROOT = Path(__file__).resolve().parents[1]
FILES = ("NOTICE", "licenses/moonbitlang-core-LICENSE", "licenses/simdutf-LICENSE", "THIRD_PARTY_NOTICES.md")
TITLE = "## 第三方署名"
CREDIT = "International Digital Economy Academy (https://www.idea.edu.cn/)."


def notices(core):
    files = {name: (ROOT / name).read_bytes() for name in FILES}
    for name, source in zip(FILES[:2], ("NOTICE", "LICENSE")):
        if files[name] != (core / source).read_bytes():
            raise ValueError(f"{name} differs from the build toolchain. Review upstream changes.")
    if (CREDIT.encode() not in files["NOTICE"]
            or CREDIT.encode() not in files["THIRD_PARTY_NOTICES.md"]
            or not files["licenses/simdutf-LICENSE"].strip()):
        raise ValueError("Missing upstream attribution")
    return files


def read_package(path):
    with ZipFile(path) as archive:
        if len(set(archive.namelist())) != len(archive.namelist()):
            raise ValueError("Duplicate ZIP entry")
        return {item.filename: archive.read(item) for item in archive.infolist()}


def verify(files, expected):
    for name in ("moon-ddl.exe", "LICENSE", "README.md"):
        if not files.get(name):
            raise ValueError(f"Missing {name}")
    for name, data in expected.items():
        if files.get(name) != data:
            raise ValueError(f"Missing or altered {name}")
    readme = files["README.md"].decode("utf-8")
    if CREDIT not in readme or "[NOTICE](NOTICE)" not in readme:
        raise ValueError("Missing README attribution")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--core", type=Path, required=True, help="Build toolchain lib/core")
    parser.add_argument("--output", type=Path, help="New ZIP path. Omit to verify only.")
    args = parser.parse_args()
    expected = notices(args.core)
    files = read_package(args.archive)
    if not args.output:
        verify(files, expected)
        print("Verified", args.archive)
        return
    output = args.output
    checksum = output.with_name(output.name + ".sha256")
    if output.exists() or checksum.exists():
        raise FileExistsError("Choose a new output name to keep existing packages intact")
    readme = files["README.md"].decode("utf-8")
    if TITLE not in readme:
        source = (ROOT / "README.md").read_text(encoding="utf-8")
        section = source[source.index(TITLE):source.index("## 快速开始")]
        readme = readme.replace("## 快速开始", section + "## 快速开始", 1)
    readme = readme.replace(args.archive.name, output.name)
    files["README.md"] = readme.encode("utf-8")
    files.update(expected)
    verify(files, expected)
    with ZipFile(output, "x", compression=ZIP_DEFLATED) as archive:
        for name, data in files.items():
            archive.writestr(name, data)
    if read_package(output) != files:
        raise ValueError("ZIP contents failed round-trip validation")
    digest = sha256(output.read_bytes()).hexdigest()
    checksum.write_text(f"{digest}  {output.name}\n", encoding="ascii")
    print(digest, output.name)


if __name__ == "__main__":
    main()
