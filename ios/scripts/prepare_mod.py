"""Prepare a mod/ data ZIP or the v1.2 archive without executing any Windows code."""
import hashlib
import io
from pathlib import Path
import re
import struct
import sys
import zipfile
import zlib

base, archive, output = map(Path, sys.argv[1:])
inner = zipfile.ZipFile(archive)
bundled = "Doom2016WeaponsMod.exe" in inner.namelist()
if bundled:
    installer = inner.read("Doom2016WeaponsMod.exe")
    for marker in reversed(list(re.finditer(b"PK\x05\x06", installer))):
        try:
            inner = zipfile.ZipFile(io.BytesIO(installer[:marker.start() + 22]))
        except (ValueError, zipfile.BadZipFile):
            continue
        if "mod/" in inner.namelist():
            break
    else:
        raise ValueError("No embedded mod archive")

def require(condition, message):
    if not condition:
        raise ValueError(message)

index = bytearray((base / "gameresources.pindex").read_bytes())
original_hash = hashlib.sha256(index).hexdigest()
patch = base / "gameresources.patch"
start = patch.stat().st_size
tail = bytearray()
records = {}
offset = 36
for _ in range(int.from_bytes(index[32:36], "big")):
    offset += 4
    strings = []
    for field in range(3):
        size = int.from_bytes(index[offset:offset+4], "little")
        offset += 4
        strings.append(bytes(index[offset:offset+size]))
        offset += size
    kind, name, path = strings
    records.setdefault((path, kind), []).append(offset)
    offset += 21
require(offset == len(index), "Unknown index version")

seen = set()
for entry in inner.infolist():
    if not entry.filename.startswith("mod/") or entry.is_dir():
        continue
    path, _, kind = entry.filename[4:].partition(";")
    key = (path.encode(), (kind or "file").encode())
    matches = records.get(key, [])
    require(len(matches) == 1 and key not in seen, path)
    seen.add(key)
    pos = matches[0]
    address, size, packed, flags, source = struct.unpack_from(">QIIIB", index, pos)
    require(source in (0, 1) and flags == 0, path)
    container = patch if source else base / "gameresources.resources"
    with container.open("rb") as stream:
        stream.seek(address)
        original = zlib.decompressobj(-15).decompress(stream.read(packed))
    require(len(original) == size and entry.file_size < 16000000, path)
    replacement = inner.read(entry)
    require(0 < len(replacement) <= 16000000, path)
    compressor = zlib.compressobj(9, wbits=-15)
    payload = compressor.compress(replacement) + compressor.flush(zlib.Z_SYNC_FLUSH)
    require(zlib.decompressobj(-15).decompress(payload) == replacement, path)
    struct.pack_into(">QIIIB", index, pos, start + len(tail), len(replacement), len(payload), flags, 1)
    tail.extend(payload)
require(seen and (not bundled or len(seen) == 111), "Unexpected file count")
require(len(tail) <= 64 * 1024 * 1024, "Override exceeds 64 MiB")
output.mkdir(exist_ok=True)
(output / "override.pindex").write_bytes(index)
(output / "override.tail").write_bytes(tail)
(output / "source.sha256").write_text(original_hash)
(output / "patch.size").write_text(str(start))
print(len(seen), "verified overrides,", len(tail), "additional bytes")

(output / "pack.sha256").write_text(hashlib.sha256(index + tail).hexdigest())
