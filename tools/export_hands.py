"""从 IAS 动作源 的变形指骨读取局部旋转，供 50 骨演武预览读取。主场景 20 骨动作无须附加指骨轨道。
Blender -b --factory-startup --disable-autoexec -P export_hands.py -- SOURCE_FOLDER hands.json
"""
import sys
import json
import hashlib
from pathlib import Path
import bpy
from mathutils import Matrix, Quaternion


def export(folder, dest):
    record = {"rate": 24, "sources": {}, "clips": {}}
    for index in ("05", "06", "07", "08", "14", "15", "16", "17", "18"):
        matches = list(folder.glob(index + "_*.blend"))
        src, = matches
        bpy.ops.wm.open_mainfile(filepath=str(src), load_ui=False, use_scripts=False)
        scene = bpy.context.scene
        arm = bpy.data.objects["ren"]
        if arm.mode != "OBJECT":
            bpy.ops.object.mode_set(mode="OBJECT")
        for obj in scene.objects:
            if obj.type in ("MESH", "CURVE"):
                obj.hide_viewport = True
        arm.animation_data.use_nla = False
        record["sources"][src.name] = hashlib.sha256(src.read_bytes()).hexdigest()
        fingers = [arm.pose.bones[side + digit + str(i)]
                   for side in ("Left", "Right") for digit in ("Thumb", "Index", "Middle", "Ring", "Pinky")
                   for i in (1, 2, 3)]
        names = [b.name for b in fingers]
        if record.setdefault("bones", names) != names:
            raise ValueError("指骨不匹配 " + src.name)
        for act in bpy.data.actions:
            if act.name.startswith("演示_"):
                continue
            if act.name in record["clips"]:
                raise ValueError("有重名动作 " + act.name)
            if not act.slots or not act.slots[0]:
                raise ValueError("缺少骨架动作槽 " + act.name)
            arm.animation_data.action = None
            for b in arm.pose.bones:
                if b.bone.use_deform or b.name.startswith(("CTRL_", "FK_")):
                    b.matrix_basis = Matrix.Identity(4)
            arm.animation_data.action = act
            arm.animation_data.action_slot = act.slots[0]
            start, stop = map(round, act.frame_range)
            rotations = [[] for b in fingers]
            for frame in range(start, stop + 1):
                scene.frame_set(frame)
                for i, b in enumerate(fingers):
                    q = (b.parent.matrix.inverted() @ b.matrix).to_quaternion()
                    if q.w < 0:
                        q.negate()
                    rotations[i].append([round(t, 6) for t in (q.x, q.y, q.z, q.w)])
            # 无变化的握紧姿态只保留一帧。放箭和出手等手势保留逐帧插值。
            for keys in rotations:
                if max(abs(x - y) for q in keys for x, y in zip(q, keys[0])) < 0.00002:
                    del keys[1:]
            record["clips"][act.name] = {"n": stop - start + 1, "rotations": rotations}
    missing = {"switch_down", "switch_up", "switch_left"}.difference(record["clips"])
    if missing:
        raise ValueError("缺少武器切换动作 " + ", ".join(sorted(missing)))
    dest.write_text(json.dumps(record, ensure_ascii=False, separators=(",", ":")), encoding="utf8")
    print("Finger pose clips:", len(record["clips"]), dest.stat().st_size)


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]
    export(Path(args[0]).resolve(), Path(args[1]).resolve())
