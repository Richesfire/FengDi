"""从当前 Blender 文件读取可编辑动作，保留游戏中既有的三档网格、静置骨架和贴图。"""
import argparse
import json
import math
from pathlib import Path
import struct
import sys

import bpy
from mathutils import Matrix, Quaternion, Vector

REQUIRED = (
    "idle", "walk", "walk_back", "trot", "canter", "gallop",
    "turn_in_place_left", "turn_in_place_right", "turn_left", "turn_right",
    "jump", "land", "land_run", "rear", "kick", "stop",
    "fd_horse_watch", "fd_horse_shake", "fd_horse_rest", "fd_horse_breathe",
    "walk_start", "quick_start", "quick_stop", "rein_halt", "canter_right", "gallop_right",
)
LOOPS = set(REQUIRED) - {"turn_left", "turn_right", "jump", "land", "land_run", "rear", "kick", "stop",
                         "walk_start", "quick_start", "quick_stop", "rein_halt"}
TO_Y_UP = Matrix.Rotation(-math.pi / 2, 4, "X")


def read_model(path):
    raw = path.read_bytes()
    magic, version, length, size, tag = struct.unpack_from("<4sIII4s", raw)
    if (magic, version, length, tag) != (b"glTF", 2, len(raw), b"JSON"):
        raise ValueError("需要内嵌 GLB 2.0 游戏模板")
    data = json.loads(raw[20:20+size])
    # 本项目模板的动画在 BIN 末尾。先证明静态视图都在前段，重复导出不会累积旧动画。
    used = {skin["inverseBindMatrices"] for skin in data["skins"]}
    for mesh in data["meshes"]:
        for prim in mesh["primitives"]:
            used.add(prim["indices"])
            used.update(prim["attributes"].values())
            for target in prim.get("targets", []):
                used.update(target.values())
    views = {data["accessors"][i]["bufferView"] for i in used}
    views.update(i["bufferView"] for i in data["images"])
    if len(data["buffers"]) != 1 or len(data["skins"]) != 1 or len(data["meshes"]) != 3:
        raise ValueError("模板必须是栗马的三档分级模型")
    for anim in data["animations"]:
        for sampler in anim["samplers"]:
            if min(sampler["input"], sampler["output"]) <= max(used):
                raise ValueError("源模型布局已变化，请先检查静态资源和动画的分段")
    data["bufferViews"] = data["bufferViews"][:max(views)+1]
    data["accessors"] = data["accessors"][:max(used)+1]
    end = max(v.get("byteOffset", 0) + v["byteLength"] for v in data["bufferViews"])
    data["animations"] = []
    data["asset"]["generator"] = "FengDi horse action bake / Blender"
    return data, bytearray(raw[28+size:28+size+end])


def local(bone, rest=False):
    attr = "matrix_local" if rest else "matrix"
    parent = getattr(bone.parent, attr).inverted() if bone.parent else TO_Y_UP
    return parent @ getattr(bone, attr)


def check_bind(data, rig):
    names = {i: data["nodes"][i]["name"] for i in data["skins"][0]["joints"]}
    for i, name in names.items():
        bone = rig.data.bones[name]
        node = data["nodes"][i]
        pos, rot, _ = local(bone, True).decompose()
        q = node.get("rotation", [0, 0, 0, 1])
        same = abs(rot.dot(Quaternion((q[3], *q[:3]))))
        if same < 0.999999 or (pos - Vector(node.get("translation", (0, 0, 0)))).length > 0.0001:
            raise ValueError(f"静置骨架不符 {name}，请使用相同分档的游戏模板")
        for child in node.get("children", []):
            if child in names and rig.data.bones[names[child]].parent != bone:
                raise ValueError(f"骨架父子层级不符 {name}")
    return names


def sample(rig, names, action):
    scene = bpy.context.scene
    scene.render.use_lock_interface = False
    start, end = map(round, action.frame_range)
    fps = scene.render.fps / scene.render.fps_base
    if not (0 < end - start <= 3600 and fps > 0):
        raise ValueError(f"请检查动作范围 {action.name}")
    rig.animation_data.action = None
    for p in rig.pose.bones:
        p.matrix_basis = Matrix.Identity(4)
    rig.animation_data.action = action
    rig.animation_data.action_slot = action.slots[0]
    graph = bpy.context.evaluated_depsgraph_get()
    values = {(i, path): [] for i in names for path in ("translation", "rotation")}
    for frame in range(start, end+1):
        scene.frame_set(frame)
        bones = rig.evaluated_get(graph).pose.bones
        for i, name in names.items():
            pos, q, scale = local(bones[name]).decompose()
            if any(not math.isfinite(v) for v in (*pos, *q, *scale)) or max(abs(v-1) for v in scale) > .0005:
                raise ValueError(f"动作含缩放或无效数值 {action.name} {frame} {name} {scale}")
            track = values[i, "rotation"]
            if track and q.dot(track[-1]) < 0:
                q.negate()
            track.append(q)
            values[i, "translation"].append(pos)
    if action.name in LOOPS:
        for (i, path), track in values.items():
            error = (track[0]-track[-1]).length if path == "translation" else 1-abs(track[0].dot(track[-1]))
            if error > (.001 if path == "translation" else .00001):
                raise ValueError(f"{action.name} 的首尾姿势未闭合 {names[i]} {path} {error:.6f}")
    return [j / fps for j in range(end-start+1)], values


def add_track(data, blob, kind, count, floats):
    blob.extend(bytes(-len(blob) % 4))
    raw = struct.pack(f"<{len(floats)}f", *floats)
    view = {"buffer": 0, "byteOffset": len(blob), "byteLength": len(raw)}
    entry = {"bufferView": len(data["bufferViews"]), "componentType": 5126, "count": count, "type": kind}
    if kind == "SCALAR":
        entry.update(min=[floats[0]], max=[floats[-1]])
    data["bufferViews"].append(view)
    data["accessors"].append(entry)
    blob.extend(raw)
    return len(data["accessors"]) - 1


def fit_preview(source, dest, data, names, clips, keep):
    """仅为 61 骨试装文件生成随文件保存的姿势。11 号控制器文件始终是动作正本。"""
    if dest.exists() or source.resolve() == dest.resolve():
        raise ValueError("试装预览必须输出到新目录")
    bpy.ops.wm.open_mainfile(filepath=str(source), use_scripts=False)
    rig = bpy.data.objects["ma"]
    if len(rig.pose.bones) != len(names) or bpy.data.libraries:
        raise ValueError(f"不是独立的栗马试装骨架 {source.name}")
    check_bind(data, rig)
    if rig.animation_data and rig.animation_data.nla_tracks:
        raise ValueError(f"试装文件已有单独的 NLA 动作 {source.name}")
    rig.animation_data_create()
    rig.animation_data.action = None
    # 旧分件的网格残留了纯骨骼 kick 引用，无动作槽、对网格无效。任何实际网格动画仍然保护。
    for obj in bpy.data.objects:
        ad = obj.animation_data
        if obj.type == "MESH" and ad and ad.action and ad.action.name == "kick" and not ad.action_slot:
            if all(fc.data_path.startswith("pose.bones[") for layer in ad.action.layers
                   for strip in layer.strips for bag in strip.channelbags for fc in bag.fcurves):
                ad.action = None
    for old in list(bpy.data.actions):
        if old.name in REQUIRED or (old.name in {"die", "hurt"} and not old.layers):
            if old.users > int(old.use_fake_user):
                raise ValueError(f"{source.name} 还有物体使用动作 {old.name}")
            bpy.data.actions.remove(old)
    for bone in rig.pose.bones:
        bone.rotation_mode = "QUATERNION"
        bone.matrix_basis = Matrix.Identity(4)
    for key, (times, values) in clips.items():
        action = bpy.data.actions.new(key)
        action.use_fake_user = True
        action.use_frame_range = True
        action.frame_start, action.frame_end = 1, len(times)
        action.use_cyclic = key in LOOPS
        slot = action.slots.new("OBJECT", rig.name)
        layer = action.layers.new("试装预览")
        bag = layer.strips.new(type="KEYFRAME").channelbag(slot, ensure=True)
        for i, name in names.items():
            bone = rig.pose.bones[name]
            base = local(bone.bone, True).inverted()
            points, rotations = [], []
            for pos, q in zip(values[i, "translation"], values[i, "rotation"]):
                basis = base @ Matrix.Translation(pos) @ q.to_matrix().to_4x4()
                rot = basis.to_quaternion()
                if rotations and rot.dot(rotations[-1]) < 0:
                    rot.negate()
                rotations.append(rot)
                points.append(basis.translation)
            for prop, track in [("location", points), ("rotation_quaternion", rotations)]:
                # 不省略某条动作内的静止通道。直接切换动作时要重置上一条的肩髋和重心。
                path = "translation" if prop == "location" else "rotation"
                if (i, path) not in keep:
                    continue
                for axis in range(len(track[0])):
                    fc = bag.fcurves.new(bone.path_from_id(prop), index=axis, group_name=name)
                    samples = [(j+1, p[axis]) for j, p in enumerate(track)]
                    if all(abs(value - samples[0][1]) < 0.000002 for _, value in samples):
                        samples = [samples[0], samples[-1]]
                    fc.keyframe_points.add(len(samples))
                    fc.keyframe_points.foreach_set("co", [v for pair in samples for v in pair])
                    for k in fc.keyframe_points:
                        k.interpolation = "LINEAR"
                        k.select_control_point = False
                    fc.update()
    scene = bpy.context.scene
    scene.render.fps, scene.render.fps_base = 60, 1
    rig.data.pose_position = "POSE"
    rig.animation_data.action = bpy.data.actions["walk"]
    scene.frame_start, scene.frame_end = 1, len(clips["walk"][0])
    scene.frame_set(13)
    for area in bpy.context.screen.areas:
        if area.type == "DOPESHEET_EDITOR":
            area.ui_type = "DOPESHEET"
            area.spaces.active.mode = "ACTION"
    dest.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(dest), compress=True, relative_remap=False)
    print(f"HORSE_FIT_OK {source.name}")


def export(template, output, fit):
    data, blob = read_model(template)
    rig = bpy.data.objects["ma"]
    names = check_bind(data, rig)
    clips = {}
    keep = set()
    for name in REQUIRED:
        times, values = sample(rig, names, bpy.data.actions[name])
        clips[name] = times, values
        for (i, path), track in values.items():
            rest = local(rig.data.bones[names[i]], True)
            if path == "translation":
                changed = any((v - rest.translation).length > .00001 for v in track)
            else:
                q = rest.to_quaternion()
                changed = any(abs(v.dot(q)) < .9999997 for v in track)
            if changed:
                keep.add((i, path))
    # 每种动作使用同一套有效轨道，过渡回待机时也能还原上一段的姿势。
    for name, (times, values) in clips.items():
        anim = {"name": name, "samplers": [], "channels": []}
        data["animations"].append(anim)
        time_id = add_track(data, blob, "SCALAR", len(times), times)
        for i, path in sorted(keep):
            track = values[i, path]
            if path == "rotation":
                floats = [v for q in track for v in (q.x, q.y, q.z, q.w)]
                kind = "VEC4"
            else:
                floats = [v for pos in track for v in pos]
                kind = "VEC3"
            index = add_track(data, blob, kind, len(track), floats)
            anim["channels"].append({"sampler": len(anim["samplers"]), "target": {"node": i, "path": path}})
            anim["samplers"].append({"input": time_id, "output": index, "interpolation": "LINEAR"})
    data["buffers"][0]["byteLength"] = len(blob)
    meta = json.dumps(data, separators=(",", ":")).encode("utf8")
    meta += b" " * (-len(meta) % 4)
    header = struct.pack("<4sIII4s", b"glTF", 2, 28 + len(meta) + len(blob), len(meta), b"JSON")
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_bytes(header + meta + struct.pack("<I4s", len(blob), b"BIN\0") + blob)
    for source in fit:
        fit_preview(source, output.parent / "fit" / source.name, data, names, clips, keep)
    print(f"HORSE_BAKE_OK {len(names)} bones, {len(clips)} motions, {len(keep)} tracks, {output}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--template", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--fit", nargs="*", default=[], type=Path)
    args = parser.parse_args(sys.argv[sys.argv.index("--")+1:])
    if args.output.resolve() == args.template.resolve():
        parser.error("请先生成预览，再替换游戏内资源")
    export(args.template, args.output, args.fit)
