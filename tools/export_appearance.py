"""从 19 号容貌文件导出形态差和独立须髯。只读 Blender，不动 12 号试装文件。"""
import json
import sys
from pathlib import Path

import bpy
import numpy as np

FACE = ("脸宽", "颧骨", "下颌", "下巴长短", "眉峰", "眼距", "眼尾", "鼻梁", "鼻尖", "嘴宽", "嘴角")
HAIR = ("后绾", "高髻", "武髻")
BEARDS = ("短髭", "颔须", "长髯")


def points(key):
    pts = np.zeros(len(key.data) * 3, dtype=np.float32)
    key.data.foreach_get("co", pts)
    return pts.reshape(-1, 3)


def game(space):
    output = space[:, (0, 2, 1)].copy()
    output[:, 2] *= -1
    return np.round(output.astype(np.float64), 7).tolist()


def extract(obj, choices, is_base):
    mesh = obj.data
    keys = mesh.shape_keys.key_blocks
    origin = points(keys[0])
    norm = np.array(keys[0].normals_vertex_get()).reshape(-1, 3)
    part = {"positions": game(origin), "keys": {}}
    for name in choices:
        key = keys[name]
        diff = points(key) - origin
        normals = np.array(key.normals_vertex_get()).reshape(-1, 3) - norm
        if not np.isfinite(diff).all() or float(abs(diff).max()) > (.16 if choices == HAIR else .035):
            raise ValueError(f"{name} 超出安全贴合范围，请检查单位和顶点顺序")
        mask = np.logical_or(np.linalg.norm(diff, axis=1) > 1e-6, np.linalg.norm(normals, axis=1) > 1e-4)
        if not mask.any():
            if not is_base:
                continue
            raise ValueError("空的形态键 " + name)
        part["keys"][name] = {
            "index": np.nonzero(mask)[0].tolist(), "offset": game(diff[mask]), "normal": game(normals[mask])
        }
    if is_base:
        for tag in ("颜面肤色", "双手肤色", "发色") if obj.name == "RenBody" else ():
            group = obj.vertex_groups[tag].index
            part[tag] = [v.index for v in mesh.vertices if any(g.group == group and g.weight > .5 for g in v.groups)]
            if not part[tag]:
                raise ValueError("没有肤色或发色区域 " + tag)
    else:
        mesh.calc_loop_triangles()
        part["normals"] = game(norm)
        # Godot 使用顺时针正面。保留共用顶点和编辑好的法向。
        part["indices"] = [i for tri in mesh.loop_triangles for i in reversed(tri.vertices[:])]
    return part


def export(source, target):
    bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False, use_scripts=False)
    objs = bpy.context.scene.objects
    if len(objs["ren"].data.bones) != 20:
        raise ValueError("19 号文件需要保留 20 骨 ren")
    model = {}
    for item in ("RenBody", "RenKnot", *BEARDS):
        model[item] = extract(objs[item], HAIR if item == "RenKnot" else FACE, item in ("RenBody", "RenKnot"))
    target.write_text(json.dumps(model, ensure_ascii=False, separators=(",", ":")), encoding="utf8")
    print("APPEARANCE SOURCE OK", target.stat().st_size, flush=True)


if __name__ == "__main__":
    export(*(Path(p).resolve() for p in sys.argv[sys.argv.index("--") + 1:]))
