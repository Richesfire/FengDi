"""Blender 后台只读取 20 号母版。保留布片的法线、材质色和蒙皮，按顶点合并。"""
import json
import math
import sys
from pathlib import Path

import bpy

KEYS = {"prefect", "envoy", "scholar", "keeper", "seller"}


def convert(v):
    return [round(x, 6) for x in (v.x, v.z, -v.y)]


def piece(obj, bones):
    mesh = obj.data
    mesh.calc_loop_triangles()
    palette = []
    for mat in mesh.materials:
        color = mat.diffuse_color[:3]
        palette.append([round(max(0., min(1., s)) ** (1/2.2), 5) for s in color])
    shade = mesh.color_attributes.get("衣料明暗")
    if shade is not None and shade.domain != "POINT":
        raise ValueError("衣料明暗请使用逐顶点颜色属性，或移除后使用纯材质色")
    order = {}
    positions, normals, colors = [], [], []
    joints, weights, indices = [], [], []
    for tri in mesh.loop_triangles:
        for loop in reversed(tri.loops):
            index = mesh.loops[loop].vertex_index
            normal = mesh.corner_normals[loop].vector
            unit = convert((obj.matrix_world.to_3x3().inverted().transposed() @ normal).normalized())
            tag = (index, tri.material_index, *unit)
            if tag not in order:
                order[tag] = len(positions)//3
                v = mesh.vertices[index]
                positions.extend(convert(obj.matrix_world @ v.co))
                normals.extend(unit)
                tint = shade.data[index].color[:3] if shade else (1., 1., 1.)
                colors.extend(round(max(0., min(1., x*t)), 5) for x, t in zip(palette[tri.material_index], tint))
                groups = [(obj.vertex_groups[g.group].name, g.weight) for g in v.groups
                          if g.weight > .000001 and obj.vertex_groups[g.group].name in bones]
                valid = sorted(groups, key=lambda pair: -pair[1])[:4]
                total = sum(w for _, w in valid)
                if not math.isfinite(total) or total < .01:
                    raise ValueError(f"{obj.name} 有顶点未绑定 {index}")
                for i in range(4):
                    joints.append(bones.index(valid[i][0]) if i < len(valid) else 0)
                    weights.append(round(valid[i][1]/total, 7) if i < len(valid) else 0.)
            indices.append(order[tag])
    return dict(positions=positions, normals=normals, colors=colors, joints=joints, weights=weights, indices=indices)


def export(source, dest):
    bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False, use_scripts=False)
    rig = bpy.context.scene.objects["ren"]
    bones = [bone.name for bone in rig.data.bones]
    data = {}
    for obj in bpy.context.scene.objects:
        key = obj.get("fd_outfit")
        if not key:
            continue
        if key in data or obj.type != "MESH" or obj.find_armature() != rig:
            raise ValueError("请保留独立的单件衣物与原骨架 "+obj.name)
        data[key] = piece(obj, bones)
    if len(bones) != 20 or set(data) != KEYS:
        raise ValueError("冠服需要试装用的二十根骨骼和五组衣装")
    dest.write_text(json.dumps({"joints": bones, "pieces": data}, separators=(",", ":")), encoding="utf8")
    print("COSTUME SOURCE OK", len(data), dest.stat().st_size, flush=True)


if __name__ == "__main__":
    export(*(Path(p).resolve() for p in sys.argv[sys.argv.index("--")+1:]))
