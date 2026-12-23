"""Blender 内运行。源文件只读，导出时临时合并静态物件，保留人物、门和阻挡点。"""
from __future__ import annotations

import sys
from pathlib import Path

import bpy


def export(source: Path, dest: Path, kind: str) -> None:
    bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False, use_scripts=False)
    scene = bpy.context.scene
    if scene.get("fd_room") != kind:
        raise ValueError(f"{source.name} 场景属性 fd_room 需要为 {kind}")
    objects = [ob for ob in scene.objects if not ob.hide_render]
    meshes = [ob for ob in objects if ob.type == "MESH"]
    anchors = [ob for ob in objects if ob.type == "EMPTY"]
    required = {"Start", "Exit", "Solid_Desk"}
    required.update({"tavern": ["Host", "Guest", "Merc0", "Merc1", "Worker"],
                     "inn": ["Host", "Lodger0", "Lodger1", "Lodger2", "Lodger3"],
                     "chamber": ["Lodger", "LampA", "LampB", "Solid_Bed", "Solid_Chest"],
                     "court": ["Officer", "Marshal", "Envoy"]}[kind])
    names = {ob.name for ob in anchors}
    if required - names or len(meshes) < 1:
        raise ValueError(f"{source.name} 缺少定位点或建筑网格 {required - names}")
    # 家具和梁柱仍可在母版中分别移动。运行时用每种材质一个表面。
    bpy.ops.object.select_all(action="DESELECT")
    for ob in meshes:
        ob.hide_set(False)
        ob.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    shell = bpy.context.active_object
    shell.name = "Hall"
    for ob in anchors:
        ob.hide_set(False)
        ob.select_set(True)
    result = bpy.ops.export_scene.gltf(
        filepath=str(dest), export_format="GLB", use_selection=True,
        export_yup=True, export_animations=False, export_materials="EXPORT",
        export_cameras=False, export_lights=False, export_extras=True,
    )
    if "FINISHED" not in result:
        raise RuntimeError(f"未导出 {source.name}")
    print(f"ROOM OK {kind}  {len(meshes)} objects  {len(anchors)} markers  {dest.stat().st_size} bytes", flush=True)


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]
    for i in range(0, len(args), 3):
        export(Path(args[i]), Path(args[i+1]), args[i+2])
