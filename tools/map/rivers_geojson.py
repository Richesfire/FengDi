"""rivers.bin <-> GeoJSON 互转（用于手改河道）。

导出：python tools/map/rivers_geojson.py export
      生成 artifacts/rivers.geojson，可拖到 geojson.io 直接编辑

导入：python tools/map/rivers_geojson.py import
      读取 artifacts/rivers.geojson，写回 game/data/generated/rivers.bin
"""
import json
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BIN = ROOT / "game" / "data" / "generated" / "rivers.bin"
GEO = ROOT / "artifacts" / "rivers.geojson"


def read_bin():
    raw = BIN.read_bytes()
    if raw[:4] != b"RVBN":
        raise SystemExit("不是 RVBN 文件")
    _ver, count = struct.unpack_from("<II", raw, 4)
    i = 12
    lines = []
    for _ in range(count):
        n = struct.unpack_from("<I", raw, i)[0]
        i += 4 + 16
        lv = struct.unpack_from("<f", raw, i)[0]
        i += 4
        pts = [struct.unpack_from("<2f", raw, i + 8 * k) for k in range(n)]
        i += 8 * n
        lines.append((int(lv), pts))
    return lines


def write_bin(lines):
    BIN.parent.mkdir(parents=True, exist_ok=True)
    with open(BIN, "wb") as f:
        f.write(b"RVBN")
        f.write(struct.pack("<I", 1))
        f.write(struct.pack("<I", len(lines)))
        for lv, pts in lines:
            xs = [p[0] for p in pts]
            ys = [p[1] for p in pts]
            f.write(struct.pack("<I", len(pts)))
            f.write(struct.pack("<4f", min(xs), min(ys), max(xs), max(ys)))
            f.write(struct.pack("<f", float(lv)))
            for lon, lat in pts:
                f.write(struct.pack("<2f", lon, lat))
    print("写出 %s：%d 条" % (BIN.name, len(lines)))


def export():
    lines = read_bin()
    feats = []
    for k, (lv, pts) in enumerate(lines):
        feats.append({
            "type": "Feature",
            "properties": {"id": k, "level": lv},
            "geometry": {"type": "LineString",
                          "coordinates": [[round(x, 4), round(y, 4)] for x, y in pts]},
        })
    GEO.parent.mkdir(parents=True, exist_ok=True)
    GEO.write_text(json.dumps({"type": "FeatureCollection", "features": feats}, ensure_ascii=False), encoding="utf-8")
    print("导出 %d 条 -> %s（%.1f MB）" % (len(lines), GEO, GEO.stat().st_size / 1048576))
    print("把文件拖到 https://geojson.io 即可编辑，改完保存后运行 import")


def do_import():
    if not GEO.exists():
        raise SystemExit("找不到 %s" % GEO)
    d = json.loads(GEO.read_text(encoding="utf-8"))
    lines = []
    for feat in d.get("features", []):
        geom = feat.get("geometry") or {}
        gtype = geom.get("type")
        props = feat.get("properties") or {}
        try:
            lv = int(props.get("level", 3))
        except (TypeError, ValueError):
            lv = 3
        # 兼容 LineString 和 QGIS 合并出来的 MultiLineString（每段拆成一条）
        parts = []
        if gtype == "LineString":
            parts = [geom.get("coordinates", [])]
        elif gtype == "MultiLineString":
            parts = geom.get("coordinates", [])
        for part in parts:
            pts = [(float(c[0]), float(c[1])) for c in part if len(c) >= 2]
            if len(pts) >= 2:
                lines.append((lv, pts))
    if not lines:
        raise SystemExit("geojson 里没有 LineString")
    write_bin(lines)


# 导入后提醒重生成水位表
if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "export"
    export() if cmd == "export" else do_import()
