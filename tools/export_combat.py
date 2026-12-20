"""Blender 后台导出武器模型或独立的补充动作。只采样用户保存的 .blend。"""
import hashlib
import json
import math
from pathlib import Path
import sys

import bpy
from mathutils import Matrix

sys.path.insert(0, str(Path(__file__).resolve().parent))
from export_refined import BONES, EXPORT_PARENT, pose


def sample(rig, scene):
    fps = scene.render.fps / scene.render.fps_base
    if fps != 24:
        raise ValueError("战斗源动作请保持 24 帧/秒")
    y_up = Matrix.Rotation(-math.pi / 2, 4, "X") @ rig.matrix_world
    anim = rig.animation_data
    anim.use_nla = False
    result = {}
    for action in bpy.data.actions:
        if not action.name.startswith("fd_"):
            continue
        anim.action = None
        for bone in rig.pose.bones:
            bone.matrix_basis = Matrix.Identity(4)
        anim.action = action
        anim.action_slot = action.slots[0]
        start, end = [round(f) for f in action.frame_range]
        frames = []
        for f in range(start, end + 1):
            scene.frame_set(f)
            frames.append([pose((rig.pose.bones[EXPORT_PARENT[b]].matrix.inverted()
                                 if b in EXPORT_PARENT else y_up) @ rig.pose.bones[b].matrix) for b in BONES])
        result[action.name] = frames
    if not result:
        raise ValueError("没有 fd_ 开头的动作")
    return {"bones": BONES, "fps": fps, "clips": result}


def model(scene, with_string=True):
    vertices, triangles = [], []
    for obj in scene.objects:
        if obj.type != "MESH" or obj.hide_render or (not with_string and obj.name.startswith("弩弦")):
            continue
        mesh = obj.data
        mesh.calc_loop_triangles()
        offset = len(vertices)
        vertices.extend([list(obj.matrix_world @ v.co) for v in mesh.vertices])
        for t in mesh.loop_triangles:
            rgb = mesh.materials[t.material_index].diffuse_color[:3]
            triangles.append([*(offset + k for k in reversed(t.vertices)), list(rgb)])
    if not triangles:
        raise ValueError("没有可导出的弩模型")
    return {"mesh": {"vertices": vertices, "triangles": triangles}}


def export(src, output):
    bpy.ops.wm.open_mainfile(filepath=str(src), load_ui=False, use_scripts=False)
    rig = bpy.data.objects.get("ren")
    scene = bpy.context.scene
    data = sample(rig, scene) if rig else model(scene)
    if not rig:
        data["unstrung"] = model(scene, False)["mesh"]
    data.update(source=src.name, sha256=hashlib.sha256(src.read_bytes()).hexdigest())
    output.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")


if __name__ == "__main__":
    export(*map(Path, sys.argv[sys.argv.index("--") + 1:]))
