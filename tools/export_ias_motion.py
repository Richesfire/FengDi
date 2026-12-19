"""Blender --background --factory-startup --disable-autoexec --python tools/export_ias_motion.py -- SOURCE.blend OUTPUT.json

只读原件。导出 IAS 动作、参考物和骨骼的实际姿态，不导出场景、相机或重复的人物。
第二步：godot --headless --path game --script res://tools/bake_ias_motion.gd -- OUTPUT.json
"""
import hashlib
import json
import math
import pathlib
import sys

import bpy
from mathutils import Matrix


def vec(v):
    return [round(a, 8) for a in v]


def pose(t):
    p, q, s = t.decompose()
    if max(abs(x - 1.0) for x in s) > 0.0002:
        raise ValueError("骨骼含有未烘焙的缩放")
    return vec(p) + vec((q.x, q.y, q.z, q.w))


def mesh_data(obj, remove_string=False):
    mesh = obj.data
    mesh.calc_loop_triangles()
    result = {"vertices": [vec(v.co) for v in mesh.vertices], "triangles": []}
    for t in mesh.loop_triangles:
        if remove_string and any((mesh.vertices[a].co - mesh.vertices[b].co).length > .9 for a, b in t.edge_keys):
            continue
        result["triangles"].append([*reversed(t.vertices), vec(mesh.materials[t.material_index].diffuse_color)])
    return result


def export(src, dst, pole=False, extra=False):
    bpy.ops.wm.open_mainfile(filepath=str(src), load_ui=False, use_scripts=False)
    rig = bpy.data.objects["ren"]
    scene = bpy.context.scene
    names = [bone.name for bone in rig.data.bones]
    to_y_up = Matrix.Rotation(-math.pi / 2, 4, "X") @ rig.matrix_world
    result = {
        "source": src.name,
        "sha256": hashlib.sha256(src.read_bytes()).hexdigest(),
        "fps": scene.render.fps / scene.render.fps_base,
        "bones": names,
        "rest": [],
        "clips": {},
        "visuals": {},
    }
    for bone in rig.data.bones:
        basis = bone.parent.matrix_local.inverted() if bone.parent else to_y_up
        result["rest"].append(pose(basis @ bone.matrix_local))
    rig.animation_data.use_nla = False
    prefixes = ("fd_pole_",) if pole else ("dsj_", "dun_block_", "switch_")
    if pole:
        result["library"] = "pole"
    if extra:
        result["library"] = "extra"
        # 三份入口各自拥有一个系列，避免在某一份源文件里修改动作后导出到另一份的旧副本。
        entries = {"fd_bow_": "01_弓与箭.blend", "fd_throw_": "02_投掷.blend",
                   "fd_fist_": "03_空手四向与统一格挡.blend"}
        prefixes = tuple(entries)
        # 动作和兵器分目录维护。当前源库优先，另存的早期四件套仍可独立导出。
        prop_source = src.parent.parent.parent / "装备" / "兵器" / "弓箭盾与投掷件.blend"
        if not prop_source.is_file():
            prop_source = src.with_name("04_十件可编辑低模.blend")
        if not prop_source.is_file():
            raise FileNotFoundError("缺少装备/兵器/弓箭盾与投掷件.blend")
        files = [src.with_name(n) for n in entries.values()] + [prop_source]
        result["source"] = " / ".join(f.name for f in files)
        result["sha256"] = hashlib.sha256(b"".join(f.read_bytes() for f in files)).hexdigest()
        for prefix, filename in entries.items():
            if src.name == filename:
                continue
            for old in list(bpy.data.actions):
                if old.name.startswith(prefix):
                    bpy.data.actions.remove(old, do_unlink=True)
            with bpy.data.libraries.load(str(src.with_name(filename)), link=False) as (catalog, imported):
                imported.actions = [name for name in catalog.actions if name.startswith(prefix)]
    for action in bpy.data.actions:
        if not action.name.startswith(prefixes):
            continue
        rig.animation_data.action = action
        if len(action.slots) == 1:
            rig.animation_data.action_slot = action.slots[0]
        begin, end = (round(k) for k in action.frame_range)
        frames = []
        for i in range(begin, end + 1):
            scene.frame_set(i)
            row = []
            for name in names:
                b = rig.pose.bones[name]
                basis = b.parent.matrix.inverted() if b.parent else to_y_up
                row.append(pose(basis @ b.matrix))
            frames.append(row)
        result["clips"][action.name] = frames
    if extra:
        dirs = ("up", "thrust", "left", "right")
        wanted = {"fd_fist_idle_weapon", "fd_fist_block", "fd_fist_block_recover"}
        wanted.update(f"fd_fist_attack_{d}_{p}" for d in dirs for p in ("raise", "swing", "recover"))
        wanted.update(f"fd_fist_attack_combo_raise_{a}_to_{b}" for a in dirs for b in dirs)
        wanted.update(f"fd_{kind}_{p}" for kind in ("bow", "throw")
                      for p in ("idle_weapon", "ready", "hold", "release", "recover", "cancel"))
        if wanted != set(result["clips"]):
            raise ValueError(f"动作缺失或重名 {sorted(wanted ^ set(result['clips']))}")
        props = {"fd_string": mesh_data(bpy.data.objects["弓弦上"])}
        # 展示位置在物体变换，导入网格局部坐标。单箭和弓身以独立低模文件为准。
        source = prop_source
        bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False, use_scripts=False)
        props["fd_arrow"] = mesh_data(bpy.data.objects["fd_arrow_source"])
        for i in range(1, 4):
            props[f"fd_bow_t{i}"] = mesh_data(bpy.data.objects[f"w_bow_t{i}"], remove_string=True)
        result["props"] = props
        dst.write_text(json.dumps(result, ensure_ascii=False, separators=(",", ":")), encoding="utf8")
        print("[IAS] extra", len(result["clips"]), "clips", len(props), "props")
        return
    if pole:
        directions = ("up", "thrust")
        wanted = {f"fd_pole_attack_{direction}_{phase}" for direction in directions for phase in ("raise", "swing", "recover")}
        wanted.update(f"fd_pole_attack_combo_raise_{a}_to_{b}" for a in directions for b in directions)
        actual = {name for name in result["clips"] if name.startswith("fd_pole_attack_")}
        if wanted != actual or "fd_pole_idle_weapon" not in result["clips"]:
            raise ValueError(f"单手长杆进攻片段不符 {sorted(wanted ^ actual)}")
        dst.write_text(json.dumps(result, ensure_ascii=False, separators=(",", ":")), encoding="utf8")
        print("[IAS] pole", len(result["clips"]), "clips")
        return
    rig.animation_data.action = bpy.data.actions["dsj_idle_weapon"]
    scene.frame_set(1)
    # 使用约束求值后的相对矩阵，保留美术在源文件中指定的挂点。原件里参考物不参与渲染。
    for key, name in (("side", "单手剑"), ("off", "盾")):
        item = bpy.data.objects[name]
        binding = next(c for c in item.constraints if c.type == "CHILD_OF" and c.target == rig)
        matrix = (rig.matrix_world @ rig.pose.bones[binding.subtarget].matrix).inverted() @ item.matrix_world
        mesh = item.data
        mesh.calc_loop_triangles()
        result["visuals"][key] = {
            "bind": binding.subtarget,
            "vertices": [vec(matrix @ v.co) for v in mesh.vertices],
            "triangles": [[*reversed(t.vertices), t.polygon_index] for t in mesh.loop_triangles],
        }
    dst.write_text(json.dumps(result, ensure_ascii=False, separators=(",", ":")), encoding="utf8")
    print(f"[IAS] {result['source']} {len(names)} bones, {len(result['clips'])} clips, {result['fps']} fps")
    print("[IAS] sha256", result["sha256"])


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]
    if len(args) not in (2, 3) or (len(args) == 3 and args[2] not in ("--pole", "--extra")):
        raise SystemExit("SOURCE.blend OUTPUT.json [--pole|--extra]")
    export(pathlib.Path(args[0]).resolve(), pathlib.Path(args[1]).resolve(), pole="--pole" in args, extra="--extra" in args)
