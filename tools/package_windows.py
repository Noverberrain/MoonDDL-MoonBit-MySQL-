"""Package the native Windows x64 build, including verified attribution files."""
import os
import re
import struct
from hashlib import sha256
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

from windows_notices import ROOT, notices, read_package, verify


def main():
    version = re.search(r'^version\s*=\s*"([^"]+)"', (ROOT / "moon.mod").read_text(encoding="utf-8"), re.M)[1]
    output = ROOT / "dist" / f"MoonDDL-{version}-windows-x64.zip"
    checksum = output.with_suffix(".zip.sha256")
    output.parent.mkdir(exist_ok=True)
    if output.exists() or checksum.exists():
        raise FileExistsError("Move the previous archive and checksum before packaging")
    exe = (ROOT / "_build/native/release/build/cmd/moon-ddl/moon-ddl.exe").read_bytes()
    offset = struct.unpack_from("<I", exe, 60)[0]
    if exe[:2] != b"MZ" or exe[offset:offset + 6] != b"PE\0\0\x64\x86":
        raise ValueError("Expected a Windows x64 executable")
    core = Path(os.environ["MOON_HOME"]) / "lib/core"
    expected = notices(core)
    files = {"moon-ddl.exe": exe, **expected}
    for path in [ROOT / "LICENSE", ROOT / "README.md", *sorted((ROOT / "examples/orders").glob("*")),
                 *sorted((ROOT / "examples/drop-index").glob("*.sql")),
                 *sorted((ROOT / "examples/foreign-key").glob("*.sql"))]:
        if path.suffix in (".sql", ".md") or path.name == "LICENSE":
            files[path.relative_to(ROOT).as_posix()] = path.read_bytes()
    if output.name.encode() not in files["README.md"]:
        raise ValueError("README does not identify the current ZIP")
    verify(files, expected)
    with ZipFile(output, "x", compression=ZIP_DEFLATED) as archive:
        for name, data in files.items():
            archive.writestr(name, data)
    if read_package(output) != files:
        raise ValueError("ZIP contents failed verification")
    digest = sha256(output.read_bytes()).hexdigest()
    checksum.write_bytes(f"{digest}  {output.name}\n".encode("ascii"))
    print(digest, output.name)


if __name__ == "__main__":
    main()
