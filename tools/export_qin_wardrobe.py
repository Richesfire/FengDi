"""从 21 号秦地衣甲正本导出带蒙皮的 GLB 和同名装配清单。只读源文件。"""
from pathlib import Path
import json
import re
import sys

import bmesh
import bpy


def _unhide(branch):
    branch.exclude = False
    branch.hide_viewport = False
    branch.collection.hide_viewport = False
    for child in branch.children:
        _unhide(child)


def export(source: Path, output: Path):
    if output.suffix.lower() != '.glb' or output.exists() or output.with_suffix('.json').exists():
        raise ValueError('请指定新的 .glb 路径，并保留同名 .json 供对照')
    bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False, use_scripts=False)
    scene = bpy.context.scene
    rig = scene.objects.get('ren')
    if scene.get('fd_wardrobe') != 1 or rig is None or len(rig.data.bones) != 20:
        raise ValueError('请使用 21 号秦地衣甲的 20 骨 ren 正本')
    if bpy.context.object and bpy.context.object.mode != 'OBJECT':
        bpy.ops.object.mode_set(mode='OBJECT')
    _unhide(bpy.context.view_layer.layer_collection)
    bpy.ops.object.select_all(action='DESELECT')
    catalog = {}
    selected = [rig]
    for collection in bpy.data.collections:
        key = collection.get('fd_id')
        if not key:
            continue
        if key in catalog or not re.fullmatch('qin_(helm|body|arm|boot|cloth|shoulder)_[a-z][a-z0-9_]*', key):
            raise ValueError('物品编号无效或重复 ' + str(key))
        kind = key.split('_')[1]
        suffixes = ['']
        if kind == 'body':
            suffixes.extend(['__Front', '__Back', '__Straps'] + ['__Flap%d' % i for i in range(8)])
        if kind == 'shoulder':
            suffixes = ['__LeftGuard', '__RightGuard']
        names = {key + suffix for suffix in suffixes}
        if {part.name for part in collection.objects} != names:
            raise ValueError('检查分件名称 ' + key)
        stiffness = float(collection.get('fd_stiffness', 112))
        if not (40 <= stiffness <= 180):
            raise ValueError('裙片回弹请设置在 40 至 180 之间 ' + key)
        catalog[key] = {'kind': kind, 'vest': bool(collection.get('fd_vest')),
                        'wrap': bool(collection.get('fd_wrap')), 'stiffness': stiffness,
                        'dye': str(collection.get('fd_dye', ''))}
        selected.extend(collection.objects)
    if not catalog or scene.get('fd_total') != len(catalog):
        raise ValueError('物件数与场景属性 fd_total 不符，请检查集合')
    bones = set(rig.data.bones.keys())
    for ob in selected:
        ob.hide_set(False)
        ob.hide_render = False
        ob.select_set(True)
        if not ob.select_get():
            raise ValueError('无法选择 ' + ob.name)
        if ob == rig:
            continue
        if ob.type != 'MESH' or ob.find_armature() != rig or not ob.data.uv_layers.get('Qin_Atlas'):
            raise ValueError('检查骨架或第一组 UV ' + ob.name)
        if ob.name.endswith('Guard') and not ob.data.uv_layers.get('FD_Row'):
            raise ValueError('披膊缺少活动排 UV ' + ob.name)
        groups = {g.index for g in ob.vertex_groups if g.name in bones}
        for vertex in ob.data.vertices:
            weights = [g.weight for g in vertex.groups if g.group in groups and g.weight > 0]
            if len(weights) > 4 or abs(sum(weights) - 1.) > .0001:
                raise ValueError(f'{ob.name} 顶点 {vertex.index} 的蒙皮权重无效')
        # 多边形仅在后台导出副本中三角化，正本保留整片便于手调。
        if any(len(p.vertices) > 4 for p in ob.data.polygons):
            bm = bmesh.new()
            try:
                bm.from_mesh(ob.data)
                bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
                bm.to_mesh(ob.data)
                ob.data.update()
            finally:
                bm.free()
    bpy.context.view_layer.objects.active = rig
    output.parent.mkdir(parents=True, exist_ok=True)
    status = bpy.ops.export_scene.gltf(filepath=str(output), export_format='GLB', use_selection=True,
        export_animations=False, export_skins=True, export_influence_nb=4, export_yup=True,
        export_tangents=True, export_morph=False, export_leaf_bone=False, export_apply=False,
        export_cameras=False, export_lights=False)
    if 'FINISHED' not in status:
        raise RuntimeError('导出 GLB 失败')
    output.with_suffix('.json').write_text(json.dumps(catalog, ensure_ascii=False, indent=2, sort_keys=True), encoding='utf-8')
    print('[秦地衣甲] 导出', len(catalog), '件', len(selected) - 1, '片')


if __name__ == '__main__':
    args = sys.argv[sys.argv.index('--') + 1:]
    if len(args) != 2:
        raise SystemExit('用法 -- 21_秦地衣甲.blend 新文件.glb')
    export(*(Path(p).resolve() for p in args))
