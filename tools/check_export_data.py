"""检查《锋镝》的外置 data、导出预设、城池与植被清单。

python tools/check_export_data.py --strict
python tools/check_export_data.py --strict --dst <包含 data 的发布目录>
"""
import argparse
from dataclasses import dataclass, field
import fnmatch
import hashlib
import json
from pathlib import Path
import re
import struct
from typing import Dict, List, Set

GAME = Path(__file__).resolve().parents[1] / "game"
# 可选的本地覆盖数据。
OPTIONAL = {"raw/overlay.json"}
RETIRED = {
    "generated/terrain_contours.bin", "generated/map_contour.bin", "raw/hydro.json",
    "generated/river_carve.bin", "generated/river_water.bin", "generated/river_levels.bin",
    "generated/rivers.bin", "generated/terrain_lines.bin", "generated/test_taihang_1200m.bin",
    "generated/test_taihang_1200m.bin.json",
}
DATA_PATH = re.compile(r'''(?:\.d\(\s*["']|["']res://data/)([^"'\n]+?\.(?:bin|json|png|tres))["']''')
PACKED_PATH = re.compile(r'''(?:preload|load)\(\s*["']res://((?:assets|shaders|action)/[^"'%\n]+\.(?:gdshader|res|tres|glb|gltf))["']''')
MANIFESTS = {
    "generated/city_assets.json": ("city", (".glb",)),
    "generated/tree_assets.json": ("trees", (".glb", ".gltf")),
}


def excluded(rel: str) -> bool:
    """只排除已知开发文件，保留未来新增的运行时数据和地图底图。"""
    parts = rel.replace("\\", "/").lower().split("/")
    name = parts[-1]
    return (
        "/".join(parts) in RETIRED
        or "hydrorivers_v10_shp" in parts
        or name == "hydrorivers_v10_shp.zip"
        or name.endswith((".import", ".bak", ".tmp"))
        or ".bak." in name
        or name.endswith(("_preview.png", "_preview.jpg", "_preview.jpeg", "_preview.webp"))
        or "__pycache__" in parts
    )


def digest(path: Path) -> bytes:
    h = hashlib.sha256()
    with path.open("rb") as src:
        for block in iter(lambda: src.read(1024 * 1024), b""):
            h.update(block)
    return h.digest()


@dataclass
class Plan:
    files: Dict[str, Path] = field(default_factory=dict)
    replacements: Dict[str, bytes] = field(default_factory=dict)
    errors: List[str] = field(default_factory=list)
    notices: List[str] = field(default_factory=list)
    ignored_bytes: int = 0
    ignored_count: int = 0

    def size(self, rel: str) -> int:
        if rel in self.replacements:
            return len(self.replacements[rel])
        return self.files[rel].stat().st_size

    def matches(self, rel: str, path: Path) -> bool:
        if not path.is_file() or path.stat().st_size != self.size(rel):
            return False
        if rel in self.replacements:
            return path.read_bytes() == self.replacements[rel]
        return digest(path) == digest(self.files[rel])


def scan(game: Path):
    external, packed = set(), set()
    for base in ("scripts", "action"):
        for script in (game / base).rglob("*.gd"):
            if script.stem.endswith(("_selftest", "_test")) or script.name == "test_harness.gd":
                continue
            for line in script.read_text(encoding="utf-8-sig").splitlines():
                code = line.partition("#")[0]
                external.update(DATA_PATH.findall(code))
                packed.update(PACKED_PATH.findall(code))
    return external, packed


def _manifest(game: Path, plan: Plan, rel: str, packed: Set[str]) -> None:
    folder, suffixes = MANIFESTS[rel]
    city = folder == "city"
    directory = game / "assets" / folder
    files = sorted(p for p in directory.iterdir() if p.is_file() and p.suffix in suffixes)
    names = [p.stem if city else p.name for p in files]
    packed.update(p.relative_to(game).as_posix() for p in files)
    data = json.loads(plan.files[rel].read_text(encoding="utf-8-sig"))
    listed = data.get("files") if isinstance(data, dict) else None
    if not names or not isinstance(listed, list) or not all(isinstance(x, str) for x in listed):
        raise ValueError("模型目录为空或 files 清单格式错误")
    missing = set(listed) - set(names)
    if missing:
        raise ValueError("清单内模型缺失 " + ", ".join(sorted(missing)))
    # 导出游戏依赖清单，编辑器直接枚举目录。两者必须看到同一批模型。
    if set(listed) != set(names) or len(listed) != len(names):
        data["files"] = names
        plan.replacements[rel] = json.dumps(data, ensure_ascii=False, indent=1).encode("utf-8")
        plan.notices.append(f"仅在发布副本更新 {rel}，模型 {len(listed)} → {len(names)}")


def _geography(plan: Plan, refs: Set[str]) -> None:
    water = plan.files.get("generated/water_network.bin")
    if water:
        with water.open("rb") as src:
            header = src.read(20)
        n = struct.unpack_from("<I", header, 8)[0] if len(header) == 20 else 0
        if header[:4] != b"WRN1" or not n or water.stat().st_size != 20 + n * 28:
            plan.errors.append("generated/water_network.bin 河网文件头或河段长度不正确")
    path = plan.files.get("generated/relief_fixes.json")
    if not path:
        return
    try:
        fixes = json.loads(path.read_text(encoding="utf-8-sig"))
        if not isinstance(fixes, dict) or not fixes:
            raise ValueError("修正表为空")
        for rel in refs:
            if rel.endswith("_300m.bin") and Path(rel).name not in fixes:
                plan.errors.append(f"{rel} 缺少区域高程修正记录")
        for name, record in fixes.items():
            if Path(name).name != name or not name.endswith(".bin") or not isinstance(record, dict):
                raise ValueError("修正表中的区域名称或记录有误")
            rel = "generated/" + name
            refs.update((rel, rel + ".json"))
            if rel not in plan.files or rel + ".json" not in plan.files:
                continue
            meta = json.loads(plan.files[rel + ".json"].read_text(encoding="utf-8-sig"))
            area = plan.files[rel]
            if (not isinstance(meta, dict) or int(meta["w"]) < 2 or int(meta["h"]) < 2
                    or area.stat().st_size != 2 * int(meta["w"]) * int(meta["h"])
                    or digest(area).hex() != record.get("sha256")):
                plan.errors.append(f"{rel} 与区域尺寸或修正表校验值不符")
    except (ValueError, TypeError, KeyError) as exc:
        plan.errors.append(f"区域地形元数据错误 {exc}")


def _biomes(game: Path, plan: Plan, packed: Set[str]) -> None:
    db = game / "scripts/terrain/landform_db.gd"
    if not db.is_file():
        return
    block = re.search(r"const\s+PROFILES\s*:?=\s*\{([^}]+)\}", db.read_text(encoding="utf-8-sig"))
    expected = set(re.findall(r'\d+\s*:\s*"([^"]+)"', block[1])) if block else set()
    actual = set()
    for rel, path in plan.files.items():
        if rel.startswith("biomes/") and path.suffix == ".tres":
            packed.add("data/" + rel)
            match = re.search(r'^id\s*=\s*"([^"]+)"', path.read_text(encoding="utf-8-sig"), re.M)
            if not match or match[1] in actual:
                plan.errors.append(f"{rel} 缺少或重复地貌 id")
            else:
                actual.add(match[1])
    if not expected or expected - actual:
        plan.errors.append("地貌表无法解析或缺少配置 " + ", ".join(sorted(expected - actual)))


def build_plan(game: Path = GAME) -> Plan:
    game = Path(game).resolve()
    root = (game / "data").resolve()
    plan = Plan()
    refs, packed = scan(game)
    if not root.is_dir() or not refs:
        plan.errors.append("缺少 game/data 或未找到运行时数据引用")
        return plan
    for path in sorted(root.rglob("*")):
        if not path.is_file():
            continue
        rel = path.relative_to(root).as_posix()
        if excluded(rel):
            plan.ignored_count += 1
            plan.ignored_bytes += path.stat().st_size
            continue
        if root not in path.resolve().parents:
            plan.errors.append("外部链接不可发布 " + rel)
            continue
        plan.files[rel] = path
    # 配置表即使文件存在也可能不完整，复制前先发现无法读取的 JSON。
    for rel in sorted(refs):
        if rel.endswith(".json") and rel in plan.files and rel not in MANIFESTS:
            try:
                json.loads(plan.files[rel].read_text(encoding="utf-8-sig"))
            except ValueError as exc:
                plan.errors.append(f"数据表无法解析 {rel}，{exc}")
    for rel in MANIFESTS:
        if rel in plan.files:
            try:
                _manifest(game, plan, rel, packed)
            except (ValueError, OSError) as exc:
                plan.errors.append(f"{rel} {exc}")
    _geography(plan, refs)
    _biomes(game, plan, packed)
    # 城池和树木 glb 依赖打进资源包的图集。地表 PNG 由 Image 直接读取。
    packed.update(("data/textures/cn_city_atlas.png", "data/textures/bark_leaf_atlas.png"))
    preset = (game / "export_presets.cfg").read_text(encoding="utf-8-sig")
    settings = dict(re.findall(r'^(\w+)="(.*)"\s*$', preset.split("[preset.0.options]")[0], re.M))
    patterns = [p.strip() for p in settings.get("exclude_filter", "").split(",") if p.strip()]
    if settings.get("export_filter") != "all_resources":
        plan.errors.append("当前检查需要导出预设包含所有项目资源")
    for rel in sorted(refs):
        if rel not in plan.files and rel not in OPTIONAL:
            plan.errors.append("运行时数据缺失或误排除 data/" + rel)
        elif rel in plan.files and not plan.files[rel].stat().st_size:
            plan.errors.append("运行时数据为空 data/" + rel)
        if rel.endswith((".json", ".bin")) and not any(fnmatch.fnmatchcase("data/" + rel, p) for p in patterns):
            plan.errors.append("预设未排除外置数据 data/" + rel)
    for rel in sorted(packed):
        path = game / rel
        if not path.is_file() or not path.stat().st_size or any(fnmatch.fnmatchcase(rel, p) for p in patterns):
            plan.errors.append("包内资源缺失、为空或被预设排除 " + rel)
    return plan


def check_destination(plan: Plan, out: Path) -> List[str]:
    problems = ["发布目录含开发文件 " + p.relative_to(out).as_posix()
                for p in out.rglob("*") if p.is_file() and excluded(p.relative_to(out).as_posix())]
    for rel in plan.files:
        if not plan.matches(rel, out / rel):
            problems.append("发布文件缺失或内容不一致 " + rel)
    return problems


def report(plan: Plan) -> None:
    total = sum(plan.size(rel) for rel in plan.files)
    print(f"外置数据 {len(plan.files)} 个，{total:,} 字节。排除 {plan.ignored_count} 个开发文件，{plan.ignored_bytes:,} 字节。")
    for note in plan.notices:
        print(note)
    for problem in plan.errors:
        print("[错误]", problem)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--strict", action="store_true", help="检查失败返回非零状态")
    parser.add_argument("--dst", type=Path, help="同时逐个核验发布目录里的 data 文件")
    args = parser.parse_args()
    try:
        plan = build_plan()
        if args.dst:
            plan.errors.extend(check_destination(plan, args.dst / "data"))
    except OSError as exc:
        print("[错误]", exc)
        return 1
    report(plan)
    if not plan.errors:
        print("导出数据检查通过")
    return int(args.strict and bool(plan.errors))


if __name__ == "__main__":
    raise SystemExit(main())
