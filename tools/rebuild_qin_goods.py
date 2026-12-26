"""从 22_秦地货物.blend 重导杂货实物与透明图标。默认只预览，用 --apply 备份并安装。"""
from argparse import ArgumentParser
from array import array
from datetime import datetime
from pathlib import Path
from tempfile import TemporaryDirectory
import hashlib
import json
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
GAME = ROOT / 'game'
BAKE = 'bake_qin_goods.gd'
FILES = ('qin_goods.res', 'qin_goods_icons.res')


def geometry(parent, objects, graph):
    """局部 +Z 朝上、-Y 朝前。变换到 Godot 后 +Y 朝上、+Z 朝前。"""
    from mathutils import Matrix
    basis = Matrix(((1, 0, 0, 0), (0, 0, 1, 0), (0, -1, 0, 0), (0, 0, 0, 1)))
    vertices, indices = array('f'), array('I')
    seen = {}
    for obj in objects:
        evaluated = obj.evaluated_get(graph)
        mesh = evaluated.to_mesh()
        try:
            xf = basis @ parent.matrix_world.inverted() @ evaluated.matrix_world
            rotation = xf.to_3x3().inverted().transposed()
            reverse = xf.to_3x3().determinant() > 0
            pos = [tuple(xf @ v.co) for v in mesh.vertices]
            normals = [tuple((rotation @ p.vector).normalized()) for p in mesh.corner_normals]
            colors = [(*m.diffuse_color[:3], m.metallic, m.roughness) for m in mesh.materials]
            mesh.calc_loop_triangles()
            for tri in mesh.loop_triangles:
                if tri.area < 1.e-12:
                    raise ValueError(f'{obj.name} 有零面积三角面')
                if tri.material_index >= len(colors):
                    raise ValueError(f'{obj.name} 缺少材质')
                tint = colors[tri.material_index]
                for corner in reversed(tri.loops) if reverse else tri.loops:
                    vertex = pos[mesh.loops[corner].vertex_index] + normals[corner] + tint
                    if vertex not in seen:
                        seen[vertex] = len(seen)
                        vertices.extend(vertex)
                    indices.append(seen[vertex])
        finally:
            evaluated.to_mesh_clear()
    if not vertices or len(indices) % 3 or len(indices) > 300_000:
        raise ValueError(f'{parent.name} 的网格缺失或过大')
    # 即使美术调整上下缘，实物始终贴地，且不会因原点偏移而离开拾取位置。
    for i in range(3):
        axis = vertices[i::11]
        off = min(axis) if i == 1 else (min(axis) + max(axis)) * .5
        for j in range(i, len(vertices), 11):
            vertices[j] -= off
    if sys.byteorder == 'big':
        vertices.byteswap()
        indices.byteswap()
    return vertices.tobytes(), indices.tobytes()


def sample(folder, source):
    import bpy
    bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False, use_scripts=False)
    graph = bpy.context.evaluated_depsgraph_get()
    roots = sorted((o for o in bpy.context.scene.objects if 'asset_id' in o), key=lambda o: o.name)
    rows, used = [], set()
    with (folder / 'models.bin').open('wb') as stream:
        for parent in roots:
            key = parent['asset_id']
            if not re.fullmatch('misc_[a-z0-9_]+', key) or key in used:
                raise ValueError(f'物品编号有误或重复 {key}')
            used.add(key)
            parts = sorted((o for o in parent.children_recursive if o.type == 'MESH' and not o.hide_render),
                           key=lambda o: o.name)
            vs, ix = geometry(parent, parts, graph)
            row = {'id': key, 'source_file': source.name, 'angles': list(parent['icon_angles'])}
            if len(row['angles']) != 3:
                raise ValueError(f'{key} 的 icon_angles 应为俯角、偏航和画面旋转')
            digest = hashlib.sha256(json.dumps(row, sort_keys=True, allow_nan=False).encode())
            digest.update(vs)
            digest.update(ix)
            row.update(digest=digest.hexdigest(), chunk=[stream.tell(), len(vs), len(ix)])
            rows.append(row)
            stream.write(vs)
            stream.write(ix)
    if not rows:
        raise ValueError('源文件中没有带 asset_id 的物体')
    (folder / 'catalog.json').write_text(json.dumps(rows, ensure_ascii=False, allow_nan=False), encoding='utf8')
    print('[GOODS-SOURCE] PASS', len(rows), flush=True)


def main():
    from rebuild_motions import tools, run, one, clean_env, copy, sha, atomic_copy, write_json
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('--model', type=Path, default=ROOT.parent / 'model')
    parser.add_argument('--out', type=Path, default=ROOT.parent / ('秦地货物-' + datetime.now().strftime('%Y%m%d-%H%M%S')))
    parser.add_argument('--apply', action='store_true', help='完整校验后备份并更新游戏中的货物和图标')
    args = parser.parse_args()
    blender, godot = tools()
    source = one(args.model.resolve() / '装备/行旅', '22')
    source_hash = sha(source)
    assets = GAME / 'assets/carry'
    before = {k: sha(assets / k) for k in FILES}
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    results = out / 'assets/carry'
    results.mkdir(parents=True)
    log = out / '构建记录.txt'
    with TemporaryDirectory(prefix='fd-goods-') as tmp:
        td = Path(tmp)
        env = clean_env(td)
        env['BLENDER_USER_RESOURCES'] = str(td / 'blender')
        env['BLENDER_USER_EXTENSIONS'] = str(td / 'blender/extensions')
        env.pop('BLENDER_USER_DATAFILES', None)
        (td / 'blender/extensions').mkdir(parents=True)
        (td / 'project.godot').write_text('config_version=5\n[application]\nconfig/name="QinCargo"\n', encoding='utf8')
        copy(GAME / 'tools' / BAKE, td / BAKE)
        run([blender, '-b', '--factory-startup', '--disable-autoexec', '--python-exit-code', '7',
             '--python', Path(__file__).resolve(), '--', '--sample-goods', td, source], env, log, '[GOODS-SOURCE] PASS')
        rows = json.loads((td / 'catalog.json').read_text('utf8'))
        if args.apply:
            catalog = json.loads((GAME / 'data/generated/equipment.json').read_text('utf8'))
            expected = {item['id'] for item in catalog['items'] if item.get('kind') == 'misc'}
            mismatch = expected ^ {r['id'] for r in rows}
            if mismatch:
                raise ValueError('物品表与货物源编号不一致 ' + ', '.join(sorted(mismatch)))
        run([godot, '--path', td, '--audio-driver', 'Dummy', '--windowed', '--resolution', '256x192',
             '--script', 'res://' + BAKE, '--', results, out / '图标'], env, log, f'[GOODS-BAKE] PASS {len(rows)}')
    if any(not (results / key).is_file() or (results / key).stat().st_size < 128 for key in FILES):
        raise ValueError('货物模型或图标导出不完整')
    if sha(source) != source_hash:
        raise ValueError('导出中源文件已变化，请保存后重新执行')
    after = {name: sha(results / name) for name in FILES}
    write_json(out / '构建清单.json', {'source': source_hash, 'geometry': {x['id']: x['digest'] for x in rows},
                                  'before': before, 'after': after})
    if args.apply:
        saved = out / '更新前'
        changed = []
        try:
            for name in FILES:
                target = assets / name
                if target.is_symlink() or sha(target) != before[name]:
                    raise ValueError(f'导出中目标已变化 {name}')
                if before[name]:
                    copy(target, saved / name)
                atomic_copy(results / name, target)
                changed.append(name)
                if sha(target) != after[name]:
                    raise ValueError(f'复制后内容不一致 {name}')
        except Exception:
            for name in reversed(changed):
                target = assets / name
                if sha(target) == after[name]:
                    if before[name]:
                        atomic_copy(saved / name, target)
                    else:
                        target.unlink()
            raise
    print(f'完成 {len(rows)} 件货物与配套图标。输出在 {out}')


if __name__ == '__main__':
    if '--sample-goods' in sys.argv:
        sample(*(Path(x) for x in sys.argv[sys.argv.index('--sample-goods') + 1:]))
    else:
        main()
