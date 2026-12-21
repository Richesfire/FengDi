"""重导可编辑的佩带组件，--street 改导街市道具。默认只生成预览，--apply 安装到本机。"""
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ("javelin_case", "quiver_rear_ties", "quiver_side_ties", "parcel_linen")


STREET = ("street_awning", "street_indigo", "street_baskets", "street_jars", "street_bales",
          "street_tether", "street_rack", "street_wood", "street_sign")


def sample():
    keys = STREET if "--sample-street" in sys.argv else ASSETS
    import bpy
    graph = bpy.context.evaluated_depsgraph_get()
    models = {}
    for parent in bpy.context.scene.objects:
        key = parent.get("asset_id")
        if key not in keys:
            continue
        if key in models:
            raise ValueError(f"重复模型 {key}")
        vertices, triangles = [], []
        for obj in parent.children_recursive:
            if obj.type != "MESH" or obj.hide_render:
                continue
            evaluated = obj.evaluated_get(graph)
            mesh = evaluated.to_mesh()
            try:
                xf = parent.matrix_world.inverted() @ evaluated.matrix_world
                base = len(vertices)
                vertices.extend(list(xf @ v.co) for v in mesh.vertices)
                mesh.calc_loop_triangles()
                for tri in mesh.loop_triangles:
                    mat = mesh.materials[tri.material_index]
                    rgb = list(mat.diffuse_color[:3])
                    indices = list(tri.vertices)
                    if xf.to_3x3().determinant() > 0:
                        indices.reverse()
                    triangles.append([*(base + i for i in indices), rgb])
            finally:
                evaluated.to_mesh_clear()
        if not triangles:
            raise ValueError(f"模型没有可导出的网格 {key}")
        models[key] = {"vertices": vertices, "triangles": triangles}
    if set(models) != set(keys):
        raise ValueError(f"请保留源文件的 asset_id，缺少 {set(keys) - set(models)}")
    Path(sys.argv[-1]).write_text(json.dumps(models, allow_nan=False), encoding="utf-8")


def main():
    from argparse import ArgumentParser
    from datetime import datetime
    from tempfile import TemporaryDirectory
    from shutil import copyfile
    from rebuild_combat import blender_exe, godot_exe, run, _environment
    p = ArgumentParser(description=__doc__)
    p.add_argument("--model", type=Path, default=ROOT.parent / "model")
    p.add_argument("--out", type=Path, default=ROOT / "work" / ("carry-" + datetime.now().strftime("%Y%m%d-%H%M%S")))
    p.add_argument("--street", action="store_true", help="导出 01 号坊市与驿路")
    p.add_argument("--apply", action="store_true")
    args = p.parse_args()
    src = (args.model / "城镇" / "01_坊市与驿路.blend" if args.street else
           args.model / "装备" / "兵器" / "15_兵器_标枪袋与佩带.blend")
    mode = "street" if args.street else "carry"
    bake = "bake_street" if args.street else "bake_accessories"
    if not src.is_file():
        raise FileNotFoundError(src)
    dest = args.out.resolve()
    dest.mkdir(parents=True, exist_ok=False)
    log = dest / "导出记录.txt"
    with TemporaryDirectory(prefix="fengdi-carry-") as tmp:
        env = _environment(Path(tmp))
        raw = Path(tmp) / "carry.json"
        run([blender_exe(), "-b", "--factory-startup", "--disable-autoexec", src, "--python-exit-code", "7",
             "--python", Path(__file__).resolve(), "--", f"--sample-{mode}", raw], env, log)
        run([godot_exe(), "--headless", "--path", ROOT / "game", "--script", f"res://tools/{bake}.gd",
             "--", raw, dest], env, log, f"[{mode}] PASS")
    files = [dest / "street_goods.res"] if args.street else [dest / (name + ".res") for name in ASSETS]
    if not all(f.is_file() and f.stat().st_size > 128 for f in files):
        raise ValueError("未生成整套资源，请检查导出记录")
    if args.apply:
        where = ROOT / "game" / "assets" / ("city" if args.street else "carry")
        old = dest / "更新前"
        old.mkdir()
        for f in files:
            if (where / f.name).exists():
                copyfile(where / f.name, old / f.name)
        for f in files:
            copyfile(f, where / f.name)
    print(mode, "导出完成", dest)


if __name__ == "__main__":
    if "--sample-carry" in sys.argv or "--sample-street" in sys.argv:
        sample()
    else:
        main()
