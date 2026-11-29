"""把 ESRI Shapefile 的线要素（PolyLine / PolyLineZ）转成 rivers.bin。

不依赖 geopandas / pyshp，直接按 SHP 二进制规范读，装了 numpy 就能跑。

用法：
  python tools/map/import_shp_rivers.py 路径\\HydroRIVERS_v10.shp
  python tools/map/import_shp_rivers.py x.shp --box 60,15,140,60 --out game/data/generated/rivers.bin

说明：
  - 只读线要素（shape type 3 / 13 / 23）；
  - --box 可选，格式 minlon,minlat,maxlon,maxlat，用于裁剪；
  - 输出的 RVBN 格式与 prepare_rivers.py 一致，地图和 3D 共用。
"""
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_OUT = ROOT / "game" / "data" / "generated" / "rivers.bin"


def read_shp(path):
    """返回 [(bbox, [ (lon,lat), ... ]), ...]。"""
    data = path.read_bytes()
    file_len = struct.unpack(">i", data[24:28])[0] * 2
    pos = 100
    out = []
    while pos + 8 <= min(file_len, len(data)):
        _num, content_len = struct.unpack(">ii", data[pos:pos + 8])
        pos += 8
        clen = content_len * 2
        content = data[pos:pos + clen]
        pos += clen
        if len(content) < 4:
            continue
        stype = struct.unpack("<i", content[0:4])[0]
        if stype == 0:
            continue
        if stype not in (3, 13, 23):
            continue
        nparts, npoints = struct.unpack("<ii", content[36:44])
        parts = list(struct.unpack("<%di" % nparts, content[44:44 + 4 * nparts]))
        pstart = 44 + 4 * nparts
        pts = struct.unpack("<%dd" % (2 * npoints), content[pstart:pstart + 16 * npoints])
        parts.append(npoints)
        for k in range(nparts):
            a, b = parts[k], parts[k + 1]
            if b - a < 2:
                continue
            line = [(pts[2 * i], pts[2 * i + 1]) for i in range(a, b)]
            xs = [q[0] for q in line]
            ys = [q[1] for q in line]
            out.append(((min(xs), min(ys), max(xs), max(ys)), line))
    return out


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 1
    src = Path(sys.argv[1])
    if not src.exists():
        print("找不到", src)
        return 1

    box = None
    if "--box" in sys.argv:
        box = [float(v) for v in sys.argv[sys.argv.index("--box") + 1].split(",")]
    out = DEFAULT_OUT
    if "--out" in sys.argv:
        out = Path(sys.argv[sys.argv.index("--out") + 1])

    print("读", src.name, "...")
    lines = read_shp(src)
    print("原始线要素 %d 条" % len(lines))

    if box:
        keep = []
        for bb, line in lines:
            if bb[2] < box[0] or bb[0] > box[2] or bb[3] < box[1] or bb[1] > box[3]:
                continue
            # 简单抽稀：点距过密的降采样
            thin = [line[i] for i in range(0, len(line), max(1, len(line) // 400))]
            if len(thin) >= 2:
                keep.append(thin)
        lines = keep
        print("裁剪后 %d 条" % len(lines))

    out.parent.mkdir(parents=True, exist_ok=True)
    with open(out, "wb") as f:
        f.write(b"RVBN")
        f.write(struct.pack("<I", 1))
        f.write(struct.pack("<I", len(lines)))
        total = 0
        for bb, line in lines:
            f.write(struct.pack("<I", len(line)))
            f.write(struct.pack("<4f", bb[0], bb[1], bb[2], bb[3]))
            for lon, lat in line:
                f.write(struct.pack("<2f", lon, lat))
            total += len(line)
    print("写出 %s：%d 条 / %d 点 / %.1f MB"
          % (out.name, len(lines), total, out.stat().st_size / 1048576))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
