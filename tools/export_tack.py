"""将马具源的辔头和鞍垫分开取出。按静置骨名交接，网格和权重由 Blender 修改器求值。"""
import json
from pathlib import Path
import sys

import bpy
from mathutils import Matrix, Vector


def extract(dest):
    rig = bpy.data.objects["ma"]
    if len(rig.data.bones) != 61 or bpy.data.libraries:
        raise ValueError("请打开自带 61 骨静置骨架的马具文件")
    rig.data.pose_position = "REST"
    bpy.context.view_layer.update()
    graph = bpy.context.evaluated_depsgraph_get()
    axes = Matrix.Rotation(-1.5707963267948966, 4, "X")
    data = {name: dict(vertices=[], indices=[]) for name in ("bridle", "pad")}
    for obj in sorted(bpy.data.objects, key=lambda o: o.name):
        if obj.type != "MESH" or obj.find_armature() != rig:
            continue
        target = "bridle" if obj.name.startswith(("面颊带", "额带", "鼻革", "铜扣")) else "pad"
        mesh = data[target]
        source = obj.evaluated_get(graph)
        geometry = source.to_mesh(preserve_all_data_layers=True, depsgraph=graph)
        try:
            mat = obj.data.materials[0]
            color = list(mat.diffuse_color[:3])
            matrix = axes @ rig.matrix_world.inverted() @ obj.matrix_world
            normal = matrix.to_3x3().inverted().transposed()
            base = len(mesh["vertices"])
            centre = Vector((0, 0, 0))
            for v in geometry.vertices:
                groups = [(obj.vertex_groups[g.group].name, g.weight) for g in v.groups
                          if g.weight > .000001 and obj.vertex_groups[g.group].name in rig.data.bones]
                groups = sorted(groups, key=lambda item: -item[1])[:4]
                total = sum(weight for bone, weight in groups)
                if total <= .001:
                    raise ValueError(f"{obj.name} 有顶点无有效蒙皮")
                co = matrix @ v.co
                centre += co
                mesh["vertices"].append([*co, *(normal @ v.normal).normalized(), *color,
                                         [[bone, weight / total] for bone, weight in groups]])
            geometry.calc_loop_triangles()
            for tri in geometry.loop_triangles:
                mesh["indices"].extend(base + i for i in reversed(tri.vertices))
            # 左右鼻革铜扣位于掌缰的前端。由源文件给出马头骨局部坐标。
            if obj.name in ("铜扣.L.001", "铜扣.R.001"):
                head = axes @ rig.data.bones["head"].matrix_local
                mesh["left" if ".L." in obj.name else "right"] = list(head.inverted() @ (centre / len(geometry.vertices)))
        finally:
            source.to_mesh_clear()
    if not {"left", "right"}.issubset(data["bridle"]) or not all(piece["indices"] for piece in data.values()):
        raise ValueError("请保留鞍垫、辔头和左右鼻革铜扣")
    dest.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")), encoding="utf8")
    print("TACK_SOURCE_OK", [(n, len(m["indices"]) // 3) for n, m in data.items()])


if __name__ == "__main__":
    extract(Path(sys.argv[-1]))
