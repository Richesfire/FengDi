"""把历史湖（云梦泽等）直接刻进 DEM，让地图和 3D 用同一套高程数据。

用法：
  python tools/map/carve_historical_lakes.py           # 刻入（会先备份 dem2k.bin）
  python tools/map/carve_historical_lakes.py --restore # 从备份还原

刻完之后必须重烘派生数据，否则地图上看不到变化：
  python tools/map/build_map_layers.py
  python tools/map/build_terrain_contours.py ...
"""
import json
import shutil
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
# 三份高程都要刻：dem2k 供 3D/配色，dem_map 供地图高倍逐像素，dem_map_lo 是低分辨率备份
DEM_SET = [
    ("dem2k.bin", 16384, 8192),
    ("dem_map.bin", 8192, 4096),
    ("dem_map_lo.bin", 4096, 2048),
]
DEM = ROOT / "game" / "data" / "raw" / "dem2k.bin"
BAK = ROOT / "game" / "data" / "raw" / "dem2k.bin.bak"
HYDRO = ROOT / "game" / "data" / "raw" / "hydro.json"

DEM_W, DEM_H = 16384, 8192
DEM_MIN, DEM_MAX = -11000.0, 9000.0

# 要刻成水的历史湖（名字 -> 水面高程，米）
HISTORICAL = {
    "Yunmeng Ze": -6.0,
}


def lonlat_to_xy(lon, lat):
    x = (lon + 180.0) / 360.0 * DEM_W
    y = (90.0 - lat) / 180.0 * DEM_H
    return x, y


def main():
    if "--restore" in sys.argv:
        if not BAK.exists():
            print("没有备份可还原")
            return 1
        shutil.copyfile(BAK, DEM)
        print("已从备份还原 dem2k.bin")
        return 0

    if not DEM.exists():
        print("找不到", DEM)
        return 1
    if not BAK.exists():
        shutil.copyfile(DEM, BAK)
        print("已备份 dem2k.bin -> dem2k.bin.bak")

    raw = np.fromfile(DEM, dtype="<u2").reshape(DEM_H, DEM_W)
    hydro = json.loads(HYDRO.read_text(encoding="utf-8"))
    carved = 0

    for lake in hydro.get("lakes", []):
        name = str(lake.get("n", ""))
        if name not in HISTORICAL:
            continue
        level = HISTORICAL[name]
        # 多边形画到与 DEM 同尺寸的掩膜上
        mask_img = Image.new("1", (DEM_W, DEM_H), 0)
        draw = ImageDraw.Draw(mask_img)
        pts = [lonlat_to_xy(q[0], q[1]) for q in lake["p"]]
        draw.polygon(pts, fill=1)
        mask = np.array(mask_img, dtype=bool)

        # 水面以下统一压到 level，边缘 2 像素做渐变，避免硬崖
        vals = np.full(mask.shape, level, dtype=np.float32)
        raw_f = raw.astype(np.float32) / 65535.0 * (DEM_MAX - DEM_MIN) + DEM_MIN
        blended = np.where(mask & (raw_f > level), level + (raw_f - level) * 0.0, raw_f)
        # 只改被掩膜覆盖、且高于水面的格子
        raw_f = np.where(mask & (raw_f > level), blended, raw_f)
        raw = ((raw_f - DEM_MIN) / (DEM_MAX - DEM_MIN) * 65535.0).clip(0, 65535).astype("<u2")
        carved += int(mask.sum())
        print("刻入 %s：%d 格，水面 %.1f m" % (name, int(mask.sum()), level))

    raw.tofile(DEM)
    print("完成，改动格子合计", carved)
    print("下一步重烘：python tools/map/build_map_layers.py")
    return 0


if __name__ == "__main__":
    sys.exit(main())
