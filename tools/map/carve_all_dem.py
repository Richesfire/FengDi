"""把历史湖（云梦泽）刻进所有高程文件，保证地图低倍/高倍、3D 世界三处一致。

用法：
  python tools/map/carve_all_dem.py            # 刻入（每个文件先备份 .bak）
  python tools/map/carve_all_dem.py --restore  # 从备份还原

刻完要重烘配色层：
  python tools/map/build_map_layers.py
"""
import json
import shutil
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / "game" / "data" / "raw"
HYDRO = ROOT / "config" / "geography" / "hydro.json"
BACKUP = ROOT.parent / "FengDi_资料库" / "高程备份"

DEM_MIN, DEM_MAX = -11000.0, 9000.0

# 要刻成水的历史湖：名字 -> 水面高程（米）
HISTORICAL = {
    "Yunmeng Ze": -6.0,
}
# 已从 hydro 删除的湖，用固定多边形补（经纬度点）
EXTRA = {
    "Yunmeng Ze": [
        [112.25, 30.70], [112.75, 30.85], [113.35, 30.80], [113.85, 30.55],
        [113.95, 30.15], [113.60, 29.85], [113.00, 29.75], [112.45, 29.95],
        [112.15, 30.30],
    ],
}

DEM_FILES = [
    ("dem2k.bin", 16384, 8192),
    ("dem_map.bin", 8192, 4096),
    ("dem_map_lo.bin", 4096, 2048),
    ("dem.bin", 4096, 2048),
]


def load_polys():
    hydro = {}
    if HYDRO.exists():
        hydro = json.loads(HYDRO.read_text(encoding="utf-8"))
    polys = {}
    for lake in hydro.get("lakes", []):
        name = str(lake.get("n", ""))
        if name in HISTORICAL:
            polys[name] = lake["p"]
    for name, pts in EXTRA.items():
        if name not in polys and name in HISTORICAL:
            polys[name] = pts
    return polys


def carve_file(path, w, h, polys):
    if not path.exists():
        print("跳过（不存在）", path.name)
        return
    BACKUP.mkdir(parents=True, exist_ok=True)
    bak = BACKUP / (path.name + ".bak")
    if not bak.exists():
        shutil.copyfile(path, bak)
    arr = np.fromfile(path, dtype="<u2").reshape(h, w)
    raw = arr.astype(np.float32) / 65535.0 * (DEM_MAX - DEM_MIN) + DEM_MIN
    changed = 0
    for name, pts in polys.items():
        level = HISTORICAL[name]
        img = Image.new("1", (w, h), 0)
        d = ImageDraw.Draw(img)
        xy = [((q[0] + 180.0) / 360.0 * w, (90.0 - q[1]) / 180.0 * h) for q in pts]
        d.polygon(xy, fill=1)
        inside = np.array(img, dtype=bool)
        # 羽化：距边界 3 格内做线性过渡，去掉 2.4km 格子的台阶
        from scipy import ndimage as ndi
        dist = ndi.distance_transform_edt(inside)
        feather = max(float(min(w, h)) * 0.004, 2.0)      # 约 2~8 格
        t = np.clip(dist / feather, 0.0, 1.0)
        mask = inside & (raw > level)
        raw = np.where(mask, raw + (level - raw) * t, raw)
        changed += int(mask.sum())
    out = ((raw - DEM_MIN) / (DEM_MAX - DEM_MIN) * 65535.0).clip(0, 65535).astype("<u2")
    out.tofile(path)
    print("%-18s 刻入 %d 格（%dx%d）" % (path.name, changed, w, h))


def main():
    polys = load_polys()
    if not polys:
        print("没有要刻的历史湖")
        return 1
    if "--restore" in sys.argv:
        for name, _, _ in DEM_FILES:
            bak = BACKUP / (name + ".bak")
            if bak.exists():
                shutil.copyfile(bak, RAW / name)
                print("还原", name)
        return 0
    for name, w, h in DEM_FILES:
        carve_file(RAW / name, w, h, polys)
    print("完成，下一步：python tools/map/build_map_layers.py")
    return 0


if __name__ == "__main__":
    sys.exit(main())
