"""从 21a–21f 号 Blender 源重导秦地兵器、静置弦、单支箭与物品图标。默认只预览。"""
from argparse import ArgumentParser
from array import array
from datetime import datetime
import hashlib
import json
from pathlib import Path
import re
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = Path(__file__).resolve()
GAME = ROOT / "game"
GEOMETRY = "bake_qin_weapons.gd"
ICONS = "bake_qin_weapon_icons.gd"
CATALOG = GAME / "data/generated/equipment.json"
LEGACY = {
    "arrow": ("arrow", 3), "bow": ("bow", 3), "crossbow": ("crossbow", 1),
    "greatsword": ("great", 1), "javelin": ("javelin", 3), "lance": ("lance", 1),
    "polearm": ("polearm", 1), "shield": ("shield", 3), "spear": ("spear", 3), "sword": ("side", 3),
}


def pack_mesh(parent, graph, objects, role):
    """按材质和分裂法线合并顶点，保留刃脊。每件兵器只占一个绘制面。"""
    from mathutils import Vector
    vertices, indices = array('f'), array('I')
    seen = {}
    for obj in objects:
        evaluated = obj.evaluated_get(graph)
        mesh = evaluated.to_mesh()
        try:
            xf = parent.matrix_world.inverted() @ evaluated.matrix_world
            if role == 'missile':
                # 单箭独立排在箭箙旁边，物体原点为箭尾。静置弓、弩弦沿用本体坐标。
                xf.translation = Vector((0, 0, 0))
            rotation = xf.to_3x3().inverted().transposed()
            reverse = xf.to_3x3().determinant() > 0
            pos = [tuple(xf @ v.co) for v in mesh.vertices]
            normals = [tuple((rotation @ p.vector).normalized()) for p in mesh.corner_normals]
            colors = [(*m.diffuse_color[:3], m.metallic, m.roughness) for m in mesh.materials]
            mesh.calc_loop_triangles()
            for tri in mesh.loop_triangles:
                if tri.area < 1.e-12:
                    raise ValueError(f"{obj.name} 有零面积三角面")
                if tri.material_index >= len(colors):
                    raise ValueError(f"{obj.name} 缺少材质")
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
        raise ValueError(f"{parent.name} 的 {role} 网格缺失或过大")
    if sys.byteorder == 'big':
        vertices.byteswap()
        indices.byteswap()
    return vertices.tobytes(), indices.tobytes()


def sample(folder, sources):
    import bpy
    result = []
    ids = set()
    with (folder / 'models.bin').open('wb') as stream:
        for source in sources:
            bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False, use_scripts=False)
            graph = bpy.context.evaluated_depsgraph_get()
            roots = sorted((o for o in bpy.context.scene.objects if 'asset_id' in o), key=lambda o: o.name)
            if not roots:
                raise ValueError(f"{source} 没有标好 asset_id 的兵器")
            for parent in roots:
                key = parent['asset_id']
                if not re.fullmatch(r'w_qin_[a-z0-9_]+', key) or key in ids:
                    raise ValueError(f"{source} 的物品编号有误或重复 {key}")
                ids.add(key)
                row = {'id': key, 'source_file': source.name, 'family': parent['family'],
                       'grip_source': parent['grip_source'], 'grip_adjust': list(parent['grip_adjust'])}
                if len(row['grip_adjust']) != 3 or not re.fullmatch(r'w_[a-z0-9_]+', row['grip_source']):
                    raise ValueError(f"{key} 挂点无效")
                group = {'body': [], 'string': [], 'missile': []}
                hooks = {}
                for obj in sorted(parent.children_recursive, key=lambda x: x.name):
                    if obj.hide_render:
                        continue
                    if 'nock' in obj:
                        j = int(obj['nock'])
                        if j in hooks:
                            raise ValueError(f"{key} 重复的弭点 {j}")
                        hooks[j] = list((parent.matrix_world.inverted() @ obj.matrix_world).translation)
                    if obj.type == 'MESH':
                        group[obj.get('part', 'body')].append(obj)
                bow = row['family'] in ('bow', 'crossbow')
                if (set(hooks) != ({0, 1} if bow else set()) or not group['body'] or
                        bool(group['string']) != bow or len(group['missile']) != int(row['family'] == 'arrow')):
                    raise ValueError(f"{key} 请保留本体、双弭和弦，箭袋需有一件单支箭网格")
                row['nocks'] = [hooks[k] for k in sorted(hooks)]
                fingerprint = hashlib.sha256(json.dumps(row, sort_keys=True, allow_nan=False).encode())
                row['chunks'] = {}
                for role, parts in group.items():
                    if not parts:
                        continue
                    vs, ix = pack_mesh(parent, graph, parts, role)
                    row['chunks'][role] = [stream.tell(), len(vs), len(ix)]
                    for chunk in (vs, ix):
                        stream.write(chunk)
                        fingerprint.update(chunk)
                row['digest'] = fingerprint.hexdigest()
                result.append(row)
    with (folder / 'catalog.json').open('w', encoding='utf-8') as f:
        json.dump(result, f, ensure_ascii=False, allow_nan=False)
    print('[QIN-SOURCE] PASS', len(result), flush=True)


def main():
    from rebuild_motions import tools, run, one, clean_env, copy, sha, atomic_copy, write_json
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('--model', type=Path, default=ROOT.parent / 'model')
    parser.add_argument('--out', type=Path, default=ROOT.parent / ('秦地兵器-' + datetime.now().strftime('%Y%m%d-%H%M%S')))
    parser.add_argument('--apply', action='store_true', help='备份后更新游戏中的模型和图标')
    parser.add_argument('--legacy-icons', action='store_true', help='同时依现有 22 种初始兵器实物重制方形图标，不更改原实物')
    args = parser.parse_args()
    blender, godot = tools()
    src = [one(args.model.resolve() / '装备/兵器', '21' + c) for c in 'abcdef']
    before = {f.name: sha(f) for f in src}
    assets = GAME / 'assets/carry'
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    results = out / 'assets/carry'
    results.mkdir(parents=True)
    log = out / '构建记录.txt'
    with TemporaryDirectory(prefix='fd-qin-') as tmp:
        td = Path(tmp)
        env = clean_env(td)
        # Windows 上 Blender 也能从系统文件夹定位用户扩展。重导完全使用临时配置。
        env["BLENDER_USER_RESOURCES"] = str(td / "blender")
        env["BLENDER_USER_EXTENSIONS"] = str(td / "blender/extensions")
        env.pop("BLENDER_USER_DATAFILES", None)
        (td / "blender/extensions").mkdir(parents=True)
        (td / 'project.godot').write_text('config_version=5\n[application]\nconfig/name="QinArmory"\n', encoding='utf8')
        for file in (GEOMETRY, ICONS):
            copy(GAME / 'tools' / file, td / file)
        run([blender, '-b', '--factory-startup', '--disable-autoexec', '--python-exit-code', '7',
             '--python', SCRIPT, '--', '--sample-qin', td, *src], env, log, '[QIN-SOURCE] PASS')
        data = json.loads((td / 'catalog.json').read_text('utf8'))
        keys = {item['id'] for item in data}
        files = sorted([key + '.res' for key in keys] + ['qin_icons.res'])
        legacy = []
        if args.legacy_icons:
            for stem, (family, count) in LEGACY.items():
                for rank in range(1, count + 1):
                    key = f'w_{stem}_t{rank}'
                    digest = sha(assets / (key + '.res'))
                    if not digest:
                        raise FileNotFoundError(f'未找到原兵器模型 {key}')
                    legacy.append({'id': key, 'family': family, 'digest': digest})
            write_json(td / 'legacy.json', legacy)
            files.append('legacy_icons.res')
        previous = {name: sha(assets / name) for name in files}
        if args.apply:
            models = {row['combat']['model'] for row in json.loads(CATALOG.read_text('utf8'))['items']
                      if row.get('combat', {}).get('model', '').startswith('w_qin_')}
            if models - keys:
                raise ValueError('模型源未包含物品表引用的编号 ' + ', '.join(sorted(models - keys)))
        run([godot, '--headless', '--path', td, '--script', 'res://' + GEOMETRY, '--', results],
            env, log, f'[QIN-MESH] PASS {len(data)}')
        run([godot, '--path', td, '--audio-driver', 'Dummy', '--windowed', '--resolution', '256x192',
             '--script', 'res://' + ICONS, '--', results, out / '图标'], env, log, f'[QIN-ICON] PASS {len(data)}')
        if legacy:
            run([godot, '--path', td, '--audio-driver', 'Dummy', '--windowed', '--resolution', '256x192',
                 '--script', 'res://' + ICONS, '--', results, out / '图标', assets], env, log,
                f'[QIN-ICON] PASS {len(legacy)}')
    if any(not (results / name).is_file() or (results / name).stat().st_size < 128 for name in files):
        raise ValueError('模型或图标导出不完整')
    if any(sha(f) != before[f.name] for f in src):
        raise ValueError('导出中源文件发生变化，请保存后重新执行')
    if any(sha(assets / (x['id'] + '.res')) != x['digest'] for x in legacy):
        raise ValueError('导出中原兵器实物发生变化，请重新执行')
    updated = {name: sha(results / name) for name in files}
    write_json(out / '构建清单.json', {'sources': before, 'model_geometry': {x['id']: x['digest'] for x in data},
                                  'legacy_geometry': {x['id']: x['digest'] for x in legacy},
                                  'before': previous, 'after': updated})
    if args.apply:
        backup = out / '更新前'
        changed = []
        try:
            for name in files:
                target = assets / name
                if target.is_symlink() or sha(target) != previous[name]:
                    raise ValueError(f'导出中目标已变化 {name}')
                if previous[name]:
                    copy(target, backup / name)
                atomic_copy(results / name, target)
                changed.append(name)
                if sha(target) != updated[name]:
                    raise ValueError(f'复制后内容不一致 {name}')
        except Exception:
            for name in reversed(changed):
                target = assets / name
                if sha(target) == updated[name]:
                    if previous[name]:
                        atomic_copy(backup / name, target)
                    else:
                        target.unlink()
            raise
    print(f'完成 {len(data)} 件兵器、配套弓弩部件、飞矢和 {len(data) + len(legacy)} 张透明图标。输出在 {out}')


if __name__ == '__main__':
    if '--sample-qin' in sys.argv:
        values = [Path(x) for x in sys.argv[sys.argv.index('--sample-qin') + 1:]]
        sample(values[0], values[1:])
    else:
        main()
