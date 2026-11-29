"""整理 hydro.json：按“河名”合并同名分段，补齐段间缺口，丢掉异常长跨度的假连接。

规则（都基于数据自身的河名，不猜距离）：
  1. 同名折线按端点最近优先，依次首尾相接（四种接法）；
  2. 接的时候中间补直线点，缺口不再留白；
  3. 合并后 bbox 跨度 > 25° 的判为错误合并，回退成原始分段；
  4. 少于 2 点的段丢弃。

输出：直接改写 game/data/raw/hydro.json（先备份 .orig）。
然后重跑：python tools/map/prepare_rivers.py
"""
import json
import math
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HYDRO = ROOT / "game" / "data" / "raw" / "hydro.json"
BAK = ROOT / "game" / "data" / "raw" / "hydro.json.orig"


def dist(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def bridge(a, b, step=0.05):
    """在 a 末点与 b 首点之间补点。"""
    d = dist(a, b)
    if d < 1e-6:
        return []
    n = max(int(d / step), 1)
    return [[a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n] for k in range(1, n)]


def merge_group(seg_list):
    segs = [list(s) for s in seg_list if len(s) >= 2]
    if not segs:
        return []
    # 最长的当骨干，其余按最近端点顺序挂上去
    segs.sort(key=len, reverse=True)
    chain = segs[0]
    rest = segs[1:]
    while rest:
        best = None
        out_extras = []
    for i, s in enumerate(rest):
            for end in (0, 1):
                cand = s if end == 0 else s[::-1]
                d = dist(chain[-1], cand[0])
                if best is None or d < best[0]:
                    best = (d, i, cand)
        _, i, cand = best
        gap = dist(chain[-1], cand[0])
        if gap > 0.6:      # 缺口太大就别硬接，会拉出斜穿地图的假线
            rest.pop(i)
            out_extras.append(cand)
            continue
        chain = chain + bridge(chain[-1], cand[0]) + cand
        rest.pop(i)
    return chain, out_extras


def main():
    d = json.loads(HYDRO.read_text(encoding="utf-8"))
    if not BAK.exists():
        shutil.copyfile(HYDRO, BAK)

    groups = {}
    for r in d.get("rivers", []):
        name = str(r.get("n", ""))
        groups.setdefault(name, []).append((int(r.get("r", 5)), r["p"]))

    out = []
    fixed = 0
    for name, items in groups.items():
        level = min(lv for lv, _ in items)
        merged, extras = merge_group([p for _, p in items])
        for ex in extras:
            out.append({"r": level, "n": name, "p": ex})
        xs = [q[0] for q in merged]
        ys = [q[1] for q in merged]
        span = max(max(xs) - min(xs), max(ys) - min(ys))
        if span > 25.0 or len(merged) < 2:
            # 合并结果不可信：保留原始分段
            for _, p in items:
                out.append({"r": level, "n": name, "p": p})
            continue
        before = sum(len(p) for _, p in items)
        if len(merged) > before + 2:
            fixed += 1
        out.append({"r": level, "n": name, "p": merged})

    d["rivers"] = out
    HYDRO.write_text(json.dumps(d, ensure_ascii=False), encoding="utf-8")
    print("整理完成：%d 组 -> %d 条，补过缺口的 %d 组" % (len(groups), len(out), fixed))
    print("下一步：python tools/map/prepare_rivers.py")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
