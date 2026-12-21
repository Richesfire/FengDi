"""在 Blender 后台打开 12 号试装副本后导出。用法见 桌面交接说明。不会保存或修改源文件。"""
from pathlib import Path
import sys
import bpy
import bmesh


def export(out):
    scene = bpy.context.scene
    arm = scene.objects.get('ren')
    if not arm or arm.type != 'ARMATURE' or len(arm.data.bones) != 20:
        raise ValueError('请先打开 12 号主角试装源文件，保留原始 20 骨 ren')
    ids = ['RenBody', 'RenKnot', 'RenFeet']
    ids.extend(f'qin_{slot}_t{i}' for slot in ('helm', 'body', 'arm', 'boot', 'cloth') for i in range(1, 7))
    for i in range(1, 7):
        root = f'qin_body_t{i}__'
        ids.extend(root + f'Flap{j}' for j in range(8))
        if i > 1:
            ids.extend(root + k for k in ('Front', 'Back', 'Straps'))
        if i >= 4:
            ids.extend(f'qin_shoulder_t{i}__' + k for k in ('LeftGuard', 'RightGuard'))
    parts = [scene.objects[key] for key in ids]
    body = parts[0]
    if set(body.data.shape_keys.key_blocks.keys()) != {'Basis', 'GripLeft', 'GripRight', 'UnderGuard', 'UnderVest', 'UnderWrap'}:
        raise ValueError('请保留左右手握姿、肩袖、内衫与束裤形态键')
    for key in body.data.shape_keys.key_blocks:
        key.value = 0.0
    if bpy.context.object and bpy.context.object.mode != 'OBJECT':
        bpy.ops.object.mode_set(mode='OBJECT')
    bpy.ops.object.select_all(action='DESELECT')
    for ob in [arm] + parts:
        ob.hide_set(False)
        ob.hide_render = False
        ob.select_set(True)
        if not ob.select_get():
            raise ValueError('请打开所在集合：' + ob.name)
    bpy.context.view_layer.objects.active = arm
    for ob in parts:
        if ob.find_armature() != arm:
            raise ValueError('未绑定到 ren：' + ob.name)
        for v in ob.data.vertices:
            weights = [g.weight for g in v.groups if ob.vertex_groups[g.group].name in arm.data.bones and g.weight > 0]
            if len(weights) > 4 or abs(sum(weights) - 1.0) > .0001:
                raise ValueError(f'{ob.name} 顶点 {v.index} 的蒙皮权重无效')
    # 只处理后台打开的副本。保留原稿的整片编辑面，避免 Blender 遇到多边形就丢弃切线。
    for ob in parts:
        mesh = ob.data
        if ob is body and mesh.color_attributes.get('UnderCoat'):
            for attr in list(mesh.color_attributes):
                if attr.name != 'UnderCoat':
                    mesh.color_attributes.remove(attr)
        if mesh.uv_layers and any(len(face.vertices) > 4 for face in mesh.polygons):
            bm = bmesh.new()
            try:
                bm.from_mesh(mesh)
                bmesh.ops.triangulate(bm, faces=[face for face in bm.faces if len(face.verts) > 4])
                bm.to_mesh(mesh)
                mesh.update()
            finally:
                bm.free()
    out.parent.mkdir(parents=True, exist_ok=True)
    if out.suffix.lower() != '.glb' or out.exists():
        raise ValueError('请指定新的 .glb 文件，保留旧版供对照')
    result = bpy.ops.export_scene.gltf(filepath=str(out), export_format='GLB', use_selection=True,
        export_animations=False, export_yup=True, export_skins=True, export_influence_nb=4,
        export_apply=False, export_morph=True, export_tangents=True, export_leaf_bone=False,
        export_vertex_color="NAME", export_vertex_color_name="UnderCoat", export_all_vertex_colors=False,
        export_cameras=False, export_lights=False)
    if 'FINISHED' not in result:
        raise RuntimeError('GLB 导出失败')
    print(f'试装导出：{len(parts)} 件，{out.name}，{out.stat().st_size} 字节')


if __name__ == '__main__':
    args = sys.argv[sys.argv.index('--') + 1:]
    if len(args) != 2:
        raise SystemExit('用法：-- <12_*.blend> <新文件.glb>')
    bpy.ops.wm.open_mainfile(filepath=str(Path(args[0]).resolve()), load_ui=False, use_scripts=False)
    export(Path(args[1]).resolve())
