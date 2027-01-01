"""Record the source trees, Host ABI, toolchain and files in a staged SDK."""

import json
from pathlib import Path
import re
import subprocess
import sys


def git(directory, *args):
    return subprocess.check_output(["git", "-C", directory, *args], text=True).strip()


def source_state(directory):
    return {
        "commit": git(directory, "rev-parse", "HEAD"),
        "dirty": bool(git(directory, "status", "--porcelain", "--ignore-submodules=none")),
    }


root, sdk = map(Path, sys.argv[1:3])
header = (sdk / "include/caldril/caldril_host.h").read_text(encoding="utf-8")
abi = []
for part in ("MAJOR", "MINOR"):
    match = re.search(rf"^#define RILL_ABI_VERSION_{part}\s+(\d+)u$", header, re.MULTILINE)
    if not match:
        raise SystemExit(f"error: missing Host ABI {part.lower()} version in caldril_host.h")
    abi.append(match[1])

manifest = sdk / "caldril-sdk.json"
files = {path.relative_to(sdk).as_posix() for path in sdk.rglob("*") if path.is_file()}
files.add(manifest.name)
data = {
    "caldril-system": source_state(root),
    "caldril-vm": source_state(root / "components/caldril-vm"),
    "hostAbiVersion": ".".join(abi),
    "emscriptenVersion": sys.argv[3],
    "files": sorted(files),
}
manifest.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
