"""生成关中、太行高程栅格的稀疏修正表，保留原始二进制用于对照。"""
import hashlib
import json
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2] / "game" / "data" / "generated"
SOURCES = ("region_guanzhong_300m.bin", "region_taihang_300m.bin")


def repairs(path):
    meta = json.loads(Path(str(path) + ".json").read_text(encoding="utf-8-sig"))
    raw = path.read_bytes()
    raster = np.frombuffer(raw, "<u2").reshape(meta["h"], meta["w"])
    z = raster.astype(np.float32) * (20000 / 65535) - 11000
    padded = np.pad(z, 1, mode="edge")
    avg = (padded[:-2, 1:-1] + padded[2:, 1:-1] +
           padded[1:-1, :-2] + padded[1:-1, 2:]) * 0.25
    # 仅用于这两块内陆栅格。负高程和相邻约 300 米内的孤立尖峰多为源图坏点。
    bad = (z < 0) | (np.abs(z - avg) > 450)
    fixed = []
    for j, i in zip(*np.where(bad)):
        box = np.s_[max(0, j - 3):j + 4, max(0, i - 3):i + 4]
        neighbors = raster[box][~bad[box]]
        if neighbors.size == 0:
            raise ValueError(f"无法估算 {path.name} {i}, {j}")
        fixed.append([int(j * meta["w"] + i), int(np.median(neighbors))])
    return {"sha256": hashlib.sha256(raw).hexdigest(), "samples": fixed}


if __name__ == "__main__":
    result = {name: repairs(ROOT / name) for name in SOURCES}
    for key, data in result.items():
        print(key, len(data["samples"]))
    (ROOT / "relief_fixes.json").write_text(
        json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
