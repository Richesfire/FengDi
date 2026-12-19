"""把游戏里的地图底图导出成带地理配准的 PNG，可直接拖进 QGIS 做底图对比。

输出（FengDi_资料库/预览/qgis/）：
  map_base.png   配色 + 阴影合成图（4096×2048，覆盖 -180..180 / 90..-90）
  map_base.pgw   世界文件（QGIS 会自动配准）
  map_base.prj   WGS84 (EPSG:4326) 定义

用法：python tools/map/export_qgis_basemap.py
"""
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
GEN = ROOT / "game" / "data" / "generated"
OUT = ROOT.parent / "FengDi_资料库" / "预览" / "qgis"

COLOR = GEN / "map_color.bin"     # 8192x4096 RGB
SHADE = GEN / "map_shade.bin"     # 8192x4096 R8
W, H = 8192, 4096


def main():
    color = np.fromfile(COLOR, dtype=np.uint8).reshape(H, W, 3).astype(np.float32)
    shade = np.fromfile(SHADE, dtype=np.uint8).reshape(H, W).astype(np.float32) / 255.0

    # 和游戏内一致的阴影叠加
    img = color * (0.66 + 0.42 * shade[..., None])
    img = np.clip(img, 0, 255).astype(np.uint8)

    OUT.mkdir(parents=True, exist_ok=True)
    im = Image.fromarray(img, mode="RGB")
    im = im.resize((4096, 2048), Image.LANCZOS)
    im.save(OUT / "map_base.png")

    # 世界文件：像素宽 360/4096，行高 180/2048，左上角像素中心
    px = 360.0 / 4096.0
    py = 180.0 / 2048.0
    x0 = -180.0 + px / 2.0
    y0 = 90.0 - py / 2.0
    (OUT / "map_base.pgw").write_text(
        "%.12f\n0.0\n0.0\n%.12f\n%.12f\n%.12f\n" % (px, -py, x0, y0), encoding="ascii")

    (OUT / "map_base.prj").write_text(
        'GEOGCS["WGS 84",DATUM["WGS_1984",SPHEROID["WGS 84",6378137,298.257223563]],'
        'PRIMEM["Greenwich",0],UNIT["degree",0.0174532925199433]]', encoding="ascii")

    print("导出完成：%s" % OUT)
    print("  map_base.png  %.1f MB（4096x2048，覆盖全球）" % ((OUT / 'map_base.png').stat().st_size / 1048576))
    print("  map_base.pgw / .prj  已生成，QGIS 会自动配准")


if __name__ == "__main__":
    main()
