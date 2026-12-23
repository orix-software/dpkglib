#!/usr/bin/env python3
"""Print the database of dpkglib : check_db.py <status.db>"""
import struct
import sys

STATUS = {0: "removed", 1: "installed", 2: "half-installed", 3: "half-configured"}

def text(b):
    return b.split(b"\0")[0].decode("latin1")

data = open(sys.argv[1], "rb").read()
magic, version, length, count = struct.unpack_from("<4sBBH", data)
assert magic == b"DPKG" and version == 1 and length == 128, "bad header"
assert len(data) == 128 * (count + 1), f"{len(data)} bytes for {count} packages"
for i in range(count):
    status, name, ver, arch, size, files, desc = struct.unpack_from("<B20s12s8sIH81s", data, 128 * (i + 1))
    print("|".join([STATUS.get(status, str(status)), text(name), text(ver), text(arch), str(size), str(files), text(desc)]))
