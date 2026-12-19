"""下载旧版基础高程包。后续生成数据仍需单独恢复，见 DATA.md。

用法（在仓库根目录）：
    python tools/get_data.py                 # 下载并解压
    python tools/get_data.py --zip 路径      # 用本地 zip，不下载
    python tools/get_data.py --link-only     # 兼容旧命令，检查高程是否就位
    python tools/get_data.py --force         # 覆盖已有文件

它会：
  1. 从 GitHub Release 下载 qmc_data_v1.zip（约 280 MB）
  2. 解压到 game/data/raw/（dem2k.bin、dem_map.bin、land_mask.bin、textures/…）
  3. 数据已在工程内（game/data/raw），不需要目录联接
     —— 游戏里所有资源都走 res://data/raw/ 与 res://data/generated/

注意：landform_id.bin（预烘焙地貌编号图，32 MB）不在数据包里，
需要用 game/tools/bake_landform_id.gd 现烘，见 DATA.md。
"""
import argparse
import os
import sys
import shutil
from pathlib import Path
import urllib.request
import zipfile

REPO = "Richesfire/map"
ASSET = "qmc_data_v1.zip"
API = "https://api.github.com/repos/%s/releases" % REPO

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = os.path.join(ROOT, "game", "data", "raw")


def find_asset_url() -> str:
    req = urllib.request.Request(API, headers={"User-Agent": "qmc-get-data"})
    with urllib.request.urlopen(req, timeout=60) as r:
        import json
        releases = json.load(r)
    for rel in releases:
        for a in rel.get("assets", []):
            if a["name"] == ASSET:
                return a["browser_download_url"]
    raise SystemExit("没有找到 Release 附件 %s，请先在 GitHub 上确认 Releases 页面" % ASSET)


def download(url: str, dst: str) -> None:
    print("下载", url)
    req = urllib.request.Request(url, headers={"User-Agent": "qmc-get-data"})
    with urllib.request.urlopen(req, timeout=120) as r, open(dst, "wb") as f:
        total = int(r.headers.get("Content-Length", 0))
        done = 0
        while True:
            chunk = r.read(1 << 20)
            if not chunk:
                break
            f.write(chunk)
            done += len(chunk)
            if total:
                pct = done * 100 // total
                sys.stdout.write("\r  %d%%  %.0f/%.0f MB" % (pct, done / 1e6, total / 1e6))
                sys.stdout.flush()
    print()


def extract(zip_path: str, force: bool) -> None:
    os.makedirs(DATA, exist_ok=True)
    with zipfile.ZipFile(zip_path) as z:
        for info in z.infolist():
            if info.is_dir():
                continue
            target = (Path(DATA)/info.filename).resolve()
            if Path(DATA).resolve() not in target.parents:
                raise ValueError("压缩包路径超出数据目录 " + info.filename)
            if os.path.exists(target) and not force:
                print("跳过（已存在）", info.filename)
                continue
            os.makedirs(os.path.dirname(target), exist_ok=True)
            with z.open(info) as src, open(target, "wb") as dst:
                shutil.copyfileobj(src, dst)
            print("解压", info.filename)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--zip", help="本地已有的 zip 路径（跳过下载）")
    ap.add_argument("--force", action="store_true", help="覆盖已有文件")
    ap.add_argument("--link-only", action="store_true", help="检查高程是否就位，不下载或解压")
    args = ap.parse_args()

    if args.link_only:
        print("数据直接存放在 game/data/raw，无需联接。")
        raise SystemExit(0 if os.path.isfile(os.path.join(DATA,"dem2k.bin")) else 1)

    path = args.zip
    if not path:
        url = find_asset_url()
        path = os.path.join(ROOT, ASSET)
        download(url, path)
    extract(path, args.force)
    print("完成，数据已就位：", DATA)


if __name__ == "__main__":
    main()
