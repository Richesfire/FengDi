"""Blender -b --factory-startup --disable-autoexec -P tools/export_actors.py -- MODEL STAGE
Export the actual bodies and the animated horse. Run after export_refined.py.
The 20-bone body uses the same evaluated action data as the game libraries.
"""
from pathlib import Path
import sys
import json
import struct
import bpy

args = sys.argv[sys.argv.index("--") + 1:]
if len(args) != 2 and not (len(args) == 3 and args[2] == "--character-only"):
    raise ValueError("需要 model、临时目录，可加 --character-only")
model, stage = (Path(x).resolve() for x in args[:2])
stage.mkdir(parents=True, exist_ok=True)


def open_rig(pattern, name):
    path, = model.glob(pattern)
    bpy.ops.wm.open_mainfile(filepath=str(path), load_ui=False, use_scripts=False)
    arm = bpy.data.objects[name]
    arm.hide_set(False)
    arm.hide_viewport = False
    bpy.context.view_layer.objects.active = arm
    if arm.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def export(arm, body, name, animated=False):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in (arm, body):
        obj.hide_set(False)
        obj.hide_render = False
        obj.select_set(True)
    if arm.name == "ma" and animated:
        for level in (1, 2):
            part = bpy.data.objects["FD_Ma_LOD%d" % level]
            part.hide_set(False)
            part.hide_render = False
            part.select_set(True)
    arm.data.pose_position = "POSE" if animated else "REST"
    bpy.context.view_layer.update()
    bpy.ops.export_scene.gltf(
        filepath=str(stage / (name + ".glb")), check_existing=False, export_format="GLB",
        use_selection=True, export_animations=animated, export_animation_mode="ACTIONS",
        export_anim_single_armature=True, export_frame_range=False, export_force_sampling=True,
        export_anim_slide_to_zero=False, export_optimize_animation_size=True,
        export_rest_position_armature=True, export_skins=True, export_apply=False,
        # 战马控制器留在 Blender，游戏只接收原有的变形骨和采样结果。
        export_def_bones=bool(animated and arm.name == "ma" and arm.get("战马控制版")),
        export_vertex_color="NONE", export_tangents=True, export_influence_nb=4,
        export_all_influences=False, export_leaf_bone=False, export_morph=False)


def collapse_fingers(arm, body, names):
    remove = {bone.name for bone in arm.data.bones} - set(names)
    assert len(remove) == 30 and len(names) == 20
    for name in sorted(remove):
        group = body.vertex_groups.get(name)
        if not group:
            continue
        hand = body.vertex_groups["LeftHand" if name.startswith("Left") else "RightHand"]
        for v in body.data.vertices:
            for influence in v.groups:
                if influence.group == group.index and influence.weight > 0:
                    hand.add([v.index], influence.weight, "ADD")
                    break
        body.vertex_groups.remove(group)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    for name in sorted(remove):
        arm.data.edit_bones.remove(arm.data.edit_bones[name])
    bpy.ops.object.mode_set(mode="OBJECT")


def write_clips(path, data):
    # Insert evaluated local transforms against the newly exported skin, by bone name.
    raw = path.read_bytes()
    size = struct.unpack_from("<I", raw, 12)[0]
    doc = json.loads(raw[20:20 + size])
    buf = bytearray(raw[28 + size:])
    nodes = {n["name"]: i for i, n in enumerate(doc["nodes"])}
    assert len(doc["skins"][0]["joints"]) == 20 and len(doc["images"]) == 3

    def track(rows, kind):
        values = [x for row in rows for x in row]
        packed = struct.pack("<%df" % len(values), *values)
        view = {"buffer": 0, "byteOffset": len(buf), "byteLength": len(packed)}
        buf.extend(packed)
        acc = {"bufferView": len(doc["bufferViews"]), "componentType": 5126,
               "count": len(rows), "type": kind}
        if kind == "SCALAR":
            acc.update(min=[values[0]], max=[values[-1]])
        doc["bufferViews"].append(view)
        doc["accessors"].append(acc)
        return len(doc["accessors"]) - 1

    doc["animations"] = []
    for name, frames in data["libraries"]["refined"].items():
        # IAS clips use a one-based 24 fps timeline. Keep its duration, including the last held pose.
        times = track([[i / 24] for i in range(len(frames) + 1)], "SCALAR")
        animation = {"name": name, "channels": [], "samplers": []}
        for i, bone in enumerate(data["bones"]):
            for kind, attr, indices in [("VEC3", "translation", slice(0, 3)), ("VEC4", "rotation", slice(3, 7))]:
                rows = [frame[i][indices] for frame in frames]
                if attr == "rotation":
                    for j in range(1, len(rows)):
                        if sum(a*b for a, b in zip(rows[j-1], rows[j])) < 0:
                            rows[j] = [-v for v in rows[j]]
                rows.append(rows[-1])
                animation["channels"].append({"sampler": len(animation["samplers"]),
                                              "target": {"node": nodes[bone], "path": attr}})
                animation["samplers"].append({"input": times, "output": track(rows, kind)})
        doc["animations"].append(animation)
    assert len(doc["animations"]) == 54
    doc["buffers"][0]["byteLength"] = len(buf)
    header = json.dumps(doc, separators=(",", ":")).encode()
    header += b" " * (-len(header) % 4)
    path.write_bytes(struct.pack("<4sIII4s", b"glTF", 2, 28 + len(header) + len(buf), len(header), b"JSON")
                     + header + struct.pack("<I4s", len(buf), b"BIN\0") + buf)


arm = open_rig("人物/09_*.blend", "ren")
body = bpy.data.objects["FD_Ren_50_LOD0"]
export(arm, body, body.name)
data = json.loads((stage / "refined.json").read_text("utf8"))
collapse_fingers(arm, body, data["bones"])
body.name = "Body"
export(arm, body, "character")
write_clips(stage / "character.glb", data)
if "--character-only" not in args:
    arm = open_rig("坐骑/11_*.blend", "ma")
    body = bpy.data.objects["FD_Ma_LOD0"]
    export(arm, body, "horse", True)
