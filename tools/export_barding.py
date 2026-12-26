"""在 Blender 后台把六个马甲集合各合并为一个可蒙皮网格，保留裸马及源文件。"""
from pathlib import Path
import math
import sys

import bpy
import bmesh

EXPECTED = {f"ma_bard_t{tier}" for tier in range(1, 7)}


def export(source: Path, output: Path):
    if output.exists() or output.suffix.lower() != ".glb":
        raise ValueError("请指定新的马甲 .glb 临时文件")
    bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False, use_scripts=False)
    arm = bpy.data.objects.get("ma")
    if not arm or arm.type != 'ARMATURE' or len(arm.data.bones) != 61:
        raise ValueError("马具必须沿用栗马的 61 根骨骼")
    if bpy.data.libraries:
        raise ValueError("马甲源应包含全部材质、骨架和网格，请先本地化链接资源")
    arm.data.pose_position = 'REST'
    if bpy.context.object and bpy.context.object.mode != 'OBJECT':
        bpy.ops.object.mode_set(mode='OBJECT')
    layer = bpy.context.view_layer
    for col in layer.layer_collection.children:
        col.exclude = False
        col.hide_viewport = False
        col.collection.hide_viewport = False
    layer.update()
    arm.hide_set(False)
    arm.hide_viewport = False
    arm.hide_select = False
    arm.hide_render = False
    meshes = []
    for key in sorted(EXPECTED):
        collections = [c for c in bpy.data.collections if c.get("物品号") == key]
        if len(collections) != 1:
            raise ValueError(f"{key} 需要一个标有物品号的集合")
        bpy.ops.object.select_all(action='DESELECT')
        parts = [o for o in collections[0].all_objects if o.type == 'MESH']
        if not parts:
            raise ValueError("空马甲集合 " + key)
        for obj in parts:
            obj.hide_viewport = obj.hide_select = obj.hide_render = False
            obj.hide_set(False)
            obj.select_set(True)
            if not obj.select_get() or obj.find_armature() != arm:
                raise ValueError(f"{obj.name} 不可导出或未绑定到 ma")
            if len(obj.data.materials) != 1 or not obj.data.materials[0].name.startswith("FD_Qin_Lacquer"):
                raise ValueError(f"{obj.name} 需保留共用的秦甲图集")
            if len(obj.data.uv_layers) != 2 or obj.data.uv_layers[1].name != "FD_Drape":
                raise ValueError(f"{obj.name} 需要图集坐标和第二组 FD_Drape 挂甲坐标")
            for vertex in obj.data.vertices:
                weights = [g.weight for g in vertex.groups
                           if g.weight > 0 and obj.vertex_groups[g.group].name in arm.data.bones]
                if not 1 <= len(weights) <= 4 or not math.isclose(sum(weights), 1.0, abs_tol=.0002):
                    raise ValueError(f"{obj.name} 顶点 {vertex.index} 的权重无效")
        layer.objects.active = parts[0]
        if len(parts) > 1:
            bpy.ops.object.join()
        result = layer.objects.active
        result.name = key
        result.data.name = key
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        bm = bmesh.new()
        try:
            bm.from_mesh(result.data)
            bmesh.ops.triangulate(bm, faces=list(bm.faces))
            bm.to_mesh(result.data)
            result.data.update()
        finally:
            bm.free()
        meshes.append(result)
        print(key, "分件", len(parts), "三角面", len(result.data.polygons))
    bpy.ops.object.select_all(action='DESELECT')
    for obj in [arm, *meshes]:
        obj.select_set(True)
    layer.objects.active = arm
    output.parent.mkdir(parents=True, exist_ok=True)
    status = bpy.ops.export_scene.gltf(filepath=str(output), export_format='GLB', use_selection=True,
        export_animations=False, export_yup=True, export_skins=True, export_influence_nb=4,
        export_apply=False, export_morph=False, export_tangents=True, export_leaf_bone=False,
        export_cameras=False, export_lights=False)
    if 'FINISHED' not in status:
        raise RuntimeError("马甲 GLB 导出失败")
    print("[马甲] 已导出六套", output.name)


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]
    if len(args) != 2:
        raise SystemExit("用法 -- <战马源.blend> <新文件.glb>")
    export(*(Path(x).resolve() for x in args))
