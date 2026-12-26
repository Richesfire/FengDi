"""Blender --background --factory-startup --disable-autoexec -P export_refined.py -- source_folder motion.json

Read evaluated 20-bone clips and calibrated bone-local equipment sockets. Skip demo montages, finger tracks and the separately exported shield clip. Include the two pole weapon meshes.
The saved Action ranges define timing. Use each existing clip name once.
"""
from pathlib import Path
import hashlib
import json
import math
import sys

import bpy
from mathutils import Matrix

# Export against the runtime 20-bone hierarchy. Authoring files may insert non-deform
# parent controls for gross edits.
EXPORT_PARENT = {
    "Spine": "Hips", "Chest": "Spine", "UpperChest": "Chest",
    "Neck": "UpperChest", "Head": "Neck",
    "LeftShoulder": "UpperChest", "LeftUpperArm": "LeftShoulder",
    "LeftLowerArm": "LeftUpperArm", "LeftHand": "LeftLowerArm",
    "RightShoulder": "UpperChest", "RightUpperArm": "RightShoulder",
    "RightLowerArm": "RightUpperArm", "RightHand": "RightLowerArm",
    "LeftUpperLeg": "Hips", "LeftLowerLeg": "LeftUpperLeg",
    "LeftFoot": "LeftLowerLeg", "RightUpperLeg": "Hips",
    "RightLowerLeg": "RightUpperLeg", "RightFoot": "RightLowerLeg",
}

BONES = ["Hips", "Spine", "Chest", "UpperChest", "Neck", "Head", "LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightShoulder", "RightUpperArm", "RightLowerArm", "RightHand", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot"]

def group(name):
    if name.startswith(("dsj_", "dun_block_", "switch_")):
        return "single"
    if name.startswith("fd_polearm_"):
        return "polearm"
    if name.startswith("fd_lance_"):
        return "lance"
    if name.startswith("fd_pole_"):
        return "pole"
    if name.startswith(("fd_bow_", "fd_fist_", "fd_throw_")):
        return "extra"
    if name.startswith("s_") or name in {
        "death", "hit_empty", "idle_empty", "jump", "mount_left", "mount_right",
        "ride_gallop", "ride_trot", "ride_walk", "run_back_empty", "run_forward_empty",
        "walk_back_empty", "walk_forward_empty",
    }:
        return "refined"
    return None


def pose(m):
    p, q, scale = m.decompose()
    if max(abs(s - 1) for s in scale) > 0.0002:
        raise ValueError("Unexpected bone scale")
    return [round(x, 8) for x in (*p, q.x, q.y, q.z, q.w)]


def record_sockets(result, arm, action):
    """Read the hand-to-weapon transform from the evaluated idle pose, in bone-local metres."""
    for ob in bpy.context.scene.objects:
        if not ob.get("校准骨"):
            continue
        item = ob["物品号"]
        if item == "w_shield_t1" and action != "dsj_idle_weapon":
            continue
        if item == "w_bow_t1" and action != "fd_bow_idle_weapon":
            continue
        if item == "w_javelin_t1" and action != "fd_throw_idle_weapon":
            continue
        bone = ob["基准手"]
        anchor = arm.matrix_world @ arm.pose.bones[bone].matrix
        result["sockets"][item] = {
            "bone": bone, "transform": pose(anchor.inverted() @ ob.matrix_world),
            "source": result["source"], "control": ob["校准骨"], "action": action,
        }


def sample(src, groups, check=None):
    bpy.ops.wm.open_mainfile(filepath=str(src), load_ui=False, use_scripts=False)
    scene = bpy.context.scene
    arm = bpy.data.objects["ren"]
    ad = arm.animation_data
    ad.use_nla = False
    if arm.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    fps = scene.render.fps / scene.render.fps_base
    if abs(fps - 24) > 0.00001:
        raise ValueError("This motion set uses 24 fps")
    for obj in scene.objects:
        if obj.type in ("MESH", "CURVE") and not obj.name.startswith("参考"):
            obj.hide_viewport = True
    y_up = Matrix.Rotation(-math.pi / 2, 4, "X") @ arm.matrix_world
    bones = [arm.pose.bones[key] for key in BONES]
    rest = [pose((arm.data.bones[EXPORT_PARENT[b.name]].matrix_local.inverted()
                   if b.name in EXPORT_PARENT else y_up) @ b.bone.matrix_local)
            for b in bones]
    result = {"bones": BONES, "rest": rest, "source": src.name, "fps": fps,
              "sha256": hashlib.sha256(src.read_bytes()).hexdigest(),
              "libraries": {k: {} for k in groups}, "sockets": {}}
    # The spear slides and rolls inside the grip. A single idle offset loses that motion.
    spear = None
    if "pole" in groups:
        spear, = [o for o in scene.objects if o.get("物品号") == "w_spear_t1"]
        result["pole_grips"] = {}
    for action in bpy.data.actions:
        g = group(action.name)
        if action.name == "switch_shield" or action.name.startswith("演示_"):
            continue
        if g and g not in groups:
            raise ValueError("Motion belongs in a different file: " + action.name)
        if not g and not check:
            continue
        ad.action = None
        for pb in arm.pose.bones:
            # Socket calibration is a file-wide adjustment shared by every action.
            if pb.name.startswith(("CTRL_挂点.", "CTRL_盾挂点.")):
                continue
            if pb.name in BONES or pb.name.startswith(("CTRL_", "FK_")):
                pb.matrix_basis = Matrix.Identity(4)
        ad.action = action
        ad.action_slot = action.slots[0]
        start, end = [round(i) for i in action.frame_range]
        frames = []
        for f in range(start, end + 1):
            scene.frame_set(f)
            if f == start and action.name.endswith("_idle_weapon"):
                record_sockets(result, arm, action.name)
            if g == "pole":
                hand = arm.matrix_world @ arm.pose.bones["RightHand"].matrix
                grip = pose(hand.inverted() @ spear.matrix_world)
                result["pole_grips"].setdefault(action.name, []).append(grip)
            current = [pose((arm.pose.bones[EXPORT_PARENT[b.name]].matrix.inverted()
                              if b.name in EXPORT_PARENT else y_up) @ b.matrix)
                       for b in bones]
            if check:
                check(action.name, f - start, [b.matrix.copy() for b in bones], arm)
            frames.append(current)
        if g:
            result["libraries"][g][action.name] = frames
    for key, clips in result["libraries"].items():
        print(key, len(clips), "clips", sum(len(c) for c in clips.values()), "samples")
    result["weapons"] = {}
    for ob in scene.objects:
        key = ob.get("物品号", "")
        if key not in ("w_polearm_t1", "w_lance_t1"):
            continue
        mesh = ob.data
        mesh.calc_loop_triangles()
        triangles = []
        for t in mesh.loop_triangles:
            color = mesh.materials[t.material_index].diffuse_color
            triangles.append([*reversed(t.vertices), list(color[:3])])
        result["weapons"][key] = {"vertices": [list(v.co) for v in mesh.vertices], "triangles": triangles}
    return result


def export(folder, dst, check=None):
    data = {"libraries": {}, "sources": {}, "weapons": {}, "sockets": {}}
    parts = {"05": ["refined"], "06": ["pole"], "07": ["polearm"], "08": ["lance"],
             "14": ["single"], "15": ["single"], "16": ["refined"], "17": ["extra"]}
    for prefix, groups in parts.items():
        matches = list(folder.glob(prefix + "_*.blend"))
        if len(matches) != 1:
            raise ValueError("Expected one " + prefix + "_*.blend in the authoring folder")
        tmp = sample(matches[0], groups, check)
        for key in ("bones", "rest", "fps"):
            if key not in data:
                data[key] = tmp[key]
            elif key == "rest":
                if max(abs(x - y) for a, b in zip(data[key], tmp[key])
                       for x, y in zip(a, b)) > 0.0001:
                    raise ValueError("Rest pose changed in " + tmp["source"])
            elif data[key] != tmp[key]:
                raise ValueError("Incompatible rig or frame rate")
        for g in groups:
            if not tmp["libraries"][g]:
                continue
            origin = data["sources"].setdefault(g, {"source": "", "sha256": ""})
            clips = data["libraries"].setdefault(g, {})
            if clips.keys() & tmp["libraries"][g].keys():
                raise ValueError("Duplicate clip in " + tmp["source"])
            if origin["source"]:
                origin["source"] += " + "
                origin["sha256"] = hashlib.sha256((origin["sha256"] + tmp["sha256"]).encode()).hexdigest()
            else:
                origin["sha256"] = tmp["sha256"]
            origin["source"] += tmp["source"]
            clips.update(tmp["libraries"][g])
        if "pole_grips" in tmp:
            data["pole_grips"] = tmp["pole_grips"]
        data["weapons"].update(tmp["weapons"])
        data["sockets"].update(tmp["sockets"])
    required = {"switch_down", "switch_up", "switch_left"}
    missing = required.difference(data["libraries"].get("single", {}))
    if missing:
        raise ValueError("Missing weapon changes: " + ", ".join(sorted(missing)))
    if set(data["weapons"]) != {"w_polearm_t1", "w_lance_t1"}:
        raise ValueError("Two separate pole weapon meshes are required")
    dst.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")), encoding="utf8")


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]
    if len(args) != 2:
        raise SystemExit("Expect source_folder motion.json")
    export(Path(args[0]).resolve(), Path(args[1]).resolve())
