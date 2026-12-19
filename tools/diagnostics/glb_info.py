# -*- coding: utf-8 -*-
"""glb 体检：尺寸 / 原点 / 三角面 / 材质与贴图引用。

用法：
    python tools/diagnostics/glb_info.py <文件或目录> [...]
"""
import json
import os
import struct
import sys


def read_glb(path):
    data = open(path, "rb").read()
    magic, ver, length = struct.unpack_from("<III", data, 0)
    if magic != 0x46546C67:
        raise SystemExit("不是 glb: %s" % path)
    off = 12
    js = None
    while off < len(data):
        clen, ctype = struct.unpack_from("<II", data, off)
        chunk = data[off + 8: off + 8 + clen]
        if ctype == 0x4E4F534A:
            js = json.loads(chunk.decode("utf-8").rstrip("\x00 "))
        off += 8 + clen + ((4 - clen % 4) % 4)
    return js


def tris(js):
    total = 0
    for m in js.get("meshes", []):
        for p in m.get("primitives", []):
            idx = p.get("indices")
            if idx is not None:
                total += js["accessors"][idx]["count"] // 3
            elif p.get("attributes", {}).get("POSITION") is not None:
                total += js["accessors"][p["attributes"]["POSITION"]]["count"] // 3
    return total


def bbox(js):
    lo = [1e9, 1e9, 1e9]
    hi = [-1e9, -1e9, -1e9]
    for m in js.get("meshes", []):
        for p in m.get("primitives", []):
            acc = js["accessors"][p["attributes"]["POSITION"]]
            mn, mx = acc.get("min"), acc.get("max")
            if not mn or not mx:
                continue
            for i in range(3):
                lo[i] = min(lo[i], mn[i])
                hi[i] = max(hi[i], mx[i])
    return lo, hi


def info(path):
    js = read_glb(path)
    lo, hi = bbox(js)
    size = [hi[i] - lo[i] for i in range(3)]
    mats = js.get("materials", [])
    imgs = js.get("images", [])
    uris = sorted({i.get("uri", "<embedded>") for i in imgs})
    print("=== %s" % os.path.basename(path))
    print("  尺寸  X %.2f  Y %.2f  Z %.2f   (minY %.2f)" % (size[0], size[1], size[2], lo[1]))
    print("  X %.2f..%.2f   Y %.2f..%.2f   Z %.2f..%.2f" % (lo[0], hi[0], lo[1], hi[1], lo[2], hi[2]))
    print("  三角面 %d   材质 %d   贴图 %s" % (tris(js), len(mats), uris))
    if len(mats) > 1:
        print("  !! 材质多于 1 个：", [m.get("name", "?") for m in mats])


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    for a in sys.argv[1:]:
        if os.path.isdir(a):
            for f in sorted(os.listdir(a)):
                if f.endswith(".glb"):
                    info(os.path.join(a, f))
        else:
            info(a)
