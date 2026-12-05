# -*- coding: utf-8 -*-
"""重新生成树/灌木/岩石资产清单（data/generated/tree_assets.json）。

为什么需要：导出后 res:// 里没有 .glb 源文件，DirAccess 列不出来，
植被加载器只能读这份清单。新增/删除 assets/trees 里的模型后跑一次。

用法：python tools/gen_tree_manifest.py
"""
import io
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GAME = os.path.join(ROOT, "game")
D = os.path.join(GAME, "assets", "trees")
OUT = os.path.join(GAME, "data", "generated", "tree_assets.json")

files = sorted(f for f in os.listdir(D) if f.endswith((".glb", ".gltf")))
os.makedirs(os.path.dirname(OUT), exist_ok=True)
io.open(OUT, "w", encoding="utf-8", newline="").write(
    json.dumps({"files": files}, ensure_ascii=False, indent=0))
print("写出 %s（%d 个资产）" % (OUT, len(files)))