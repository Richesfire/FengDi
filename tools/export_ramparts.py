"""从门阙母版导出。每件只用一个材质，颜色随顶点，UV 记录表面类别。"""
import bpy
import struct
import json
import sys
from pathlib import Path

MODULES = {"cn_gate": 24, "cn_que": 12.28, "cn_wall_a": 16, "cn_wall_b": 16,
           "cn_wall_walk": 12, "cn_ramp": 24}


def paint():
    mat = bpy.data.materials.new("RammedEarth")
    mat.use_nodes = True
    tree = mat.node_tree
    bs = next(n for n in tree.nodes if n.type == 'BSDF_PRINCIPLED')
    tint = tree.nodes.new("ShaderNodeVertexColor")
    tint.layer_name = "Pigment"
    tree.links.new(tint.outputs['Color'], bs.inputs['Base Color'])
    bs.inputs["Roughness"].default_value = .91
    return mat


def export(module, detail, output, baked):
    # 展开可编辑物件的修改器，保留每件相对于空物体的朝向、平移和尺寸。
    key = module["fd_asset"]
    name = key if detail else key+"_lod1"
    points, faces, colors, finish, smooth = [], [], [], [], []
    deps = bpy.context.evaluated_depsgraph_get()
    origin = module.matrix_world.inverted()
    for item in sorted(module.children_recursive, key=lambda ob: ob.name):
        if item.type != "MESH" or item.hide_render or (not detail and item.get("fd_trim", False)):
            continue
        obj = item.evaluated_get(deps)
        tr = origin @ obj.matrix_world
        flip = tr.to_3x3().determinant() < 0
        src = obj.data
        index = len(points)
        points.extend(tuple(tr @ vertex.co) for vertex in src.vertices)
        for face in src.polygons:
            mat = src.materials[face.material_index]
            color = tuple(mat.diffuse_color[:3]) + (1.,)
            family = int(mat.get("fd_finish", 3))
            if not 1 <= family <= 6:
                raise RuntimeError("表面编号需在 1–6 之间，检查材质 "+mat.name)
            loop = [index+i for i in face.vertices]
            faces.append(tuple(reversed(loop)) if flip else tuple(loop))
            smooth.append(face.use_smooth)
            for _ in loop:
                colors.extend(color)
                finish.extend((family/8., .5))
    if not faces or not points:
        raise RuntimeError("空模块 "+name)
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(points, [], faces)
    mesh.materials.append(baked)
    for poly, flag in zip(mesh.polygons, smooth):
        poly.use_smooth = flag
    mesh.uv_layers.new(name="Finish").data.foreach_set("uv", finish)
    mesh.color_attributes.new(name="Pigment", type="FLOAT_COLOR", domain="CORNER").data.foreach_set("color", colors)
    mesh.color_attributes.active_color_index = mesh.color_attributes.render_color_index = 0
    mesh.update()
    ob = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(ob)
    bpy.ops.object.select_all(action='DESELECT')
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    dest = output/(name+".glb")
    state = bpy.ops.export_scene.gltf(filepath=str(dest), use_selection=True, export_format='GLB',
            export_animations=False, export_skins=False, export_yup=True, export_extras=False,
            export_normals=True, export_texcoords=True, export_cameras=False, export_lights=False)
    if 'FINISHED' not in state:
        raise RuntimeError("导出失败 "+name)
    blob = dest.read_bytes()
    gltf = json.loads(blob[20:20+struct.unpack_from("<I", blob, 12)[0]])
    group = gltf["meshes"][0]["primitives"]
    fields = group[0]["attributes"]
    if len(group)!=1 or not {"POSITION", "NORMAL", "TEXCOORD_0", "COLOR_0"}.issubset(fields):
        raise RuntimeError(f"{name} 材质数量、表面或颜色异常 {fields.keys()}")
    aabb = gltf["accessors"][fields["POSITION"]]
    width = aabb["max"][0] - aabb["min"][0]
    if key in ("cn_wall_a","cn_wall_b","cn_wall_walk") and abs(width-MODULES[key])>.01:
        raise ValueError(f"{name} 墙段超出拼接尺寸，预期 {MODULES[key]} 实际 {width:.3f}")
    count = gltf["accessors"][group[0]["indices"]]["count"]//3
    print(f"RAMPART OK {name} triangles {count} bytes {len(blob)}", flush=True)
    bpy.data.objects.remove(ob, do_unlink=True)
    bpy.data.meshes.remove(mesh)


def main(source, output):
    bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False, use_scripts=False)
    roots = [ob for ob in bpy.context.scene.objects if ob.get("fd_asset")]
    if len(roots) != len(MODULES) or {o["fd_asset"] for o in roots} != set(MODULES):
        raise ValueError("请保留六个模块的父物体和 fd_asset 标记")
    baked = paint()
    for root in sorted(roots, key=lambda o: o["fd_asset"]):
        for high in (True, False):
            export(root,high,output,baked)


if __name__ == "__main__":
    main(*(Path(x) for x in sys.argv[sys.argv.index("--")+1:]))
