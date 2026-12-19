"""流式读取外部 HydroRIVERS 源包。地形和游戏不依赖这个目录。"""
from contextlib import contextmanager
import os
from pathlib import Path
from zipfile import ZipFile

REPO = Path(__file__).resolve().parents[2]
DEFAULT_ZIP = REPO.parent / "FengDi_资料库" / "地理源数据" / "HydroRIVERS_v10_shp.zip"


@contextmanager
def open_member(extension):
    if extension not in ("dbf", "shp"):
        raise ValueError(extension)
    path = Path(os.environ.get("FENGDI_HYDRORIVERS_ZIP") or DEFAULT_ZIP)
    if not path.is_file():
        raise FileNotFoundError(f"找不到 {path}，请设置 FENGDI_HYDRORIVERS_ZIP 指向完整源包")
    name = "HydroRIVERS_v10." + extension
    with ZipFile(path) as archive:
        entries = [e for e in archive.infolist() if Path(e.filename).name == name]
        if len(entries) != 1:
            raise ValueError(f"{path} 中需要唯一的 {name}，实际找到 {len(entries)} 个")
        with archive.open(entries[0]) as stream:
            yield stream
