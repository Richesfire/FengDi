"""Blender -b --factory-startup -P tools/export_shield.py -- 14_*.blend shield.json"""
from pathlib import Path
import hashlib
import json
import sys

import bpy


def row(m):
    pos, q, scale = m.decompose()
    if any(abs(v - 1) > .0001 for v in scale):
        raise ValueError('盾牌或左臂有额外缩放')
    return [*pos, q.x, q.y, q.z, q.w]


def export(src, dst):
    bpy.ops.wm.open_mainfile(filepath=str(src), load_ui=False, use_scripts=False)
    scene = bpy.context.scene
    rig = scene.objects['ren']
    ad = rig.animation_data
    ad.use_nla = False
    ad.action = bpy.data.actions['switch_shield']
    ad.action_slot = ad.action.slots[0]
    bones = rig.pose.bones
    track = ['LeftShoulder', 'LeftUpperArm', 'LeftLowerArm', 'LeftHand']
    start, end = map(round, ad.action.frame_range)
    contact = scene.timeline_markers['交接'].frame
    if not start < contact < end or scene.render.fps / scene.render.fps_base != 24:
        raise ValueError('保留 24 fps，并将“交接”标记放在动作内部')
    data = dict(bones=track, contact=contact-start, frames=[], source=src.name,
                sha256=hashlib.sha256(src.read_bytes()).hexdigest())
    for frame in range(start, end+1):
        scene.frame_set(frame)
        pose = [row(bones[b].parent.matrix.inverted() @ bones[b].matrix) for b in track]
        shield = bones['CTRL_盾面'].matrix
        pose.append(row(bones['LeftUpperArm'].matrix.inverted() @ shield))
        data['frames'].append(pose)
        if frame == contact:
            data['seat'] = row(bones['UpperChest'].matrix.inverted() @ shield)
    if max(abs(v) for v in pose[-1][:6]) > .0001:
        raise ValueError('末帧盾面须贴合前臂')
    dst.write_text(json.dumps(data, ensure_ascii=False), encoding='utf8')
    print(src.name, '单动作', len(data['frames']), '帧，交接', contact)


if __name__ == '__main__':
    export(*(Path(a).resolve() for a in sys.argv[sys.argv.index('--')+1:]))
