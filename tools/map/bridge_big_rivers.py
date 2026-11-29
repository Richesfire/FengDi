"""只给长江、黄河补缺口：按端点距离+方向判断，不猜坐标。

规则：
  - 只处理河名是 Yangtze / Huang 的折线；
  - 每次找"端点距离最小"的一对；
  - 距离 < 0.5° 且两段末段方向夹角 < 60° 才接，接时中间补点；
  - 其他河一概不动。

用法：python tools/map/bridge_big_rivers.py
之后：python tools/map/prepare_rivers.py
"""
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HYDRO = ROOT / "game" / "data" / "raw" / "hydro.json"

TARGETS = {"Yangtze", "Huang"}
MAX_GAP = 0.5
MAX_ANGLE = 60.0


def d(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def heading(pts, tail=True):
    a, b = (pts[-2], pts[-1]) if tail else (pts[1], pts[0])
    v = (b[0] - a[0], b[1] - a[1])
    n = math.hypot(*v)
    return (v[0] / n, v[1] / n) if n > 1e-9 else (0.0, 0.0)


def bridge(a, b, step=0.05):
    n = max(int(d(a, b) / step), 1)
    return [[a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n] for k in range(1, n)]


def main():
    data = json.loads(HYDRO.read_text(encoding="utf-8"))
    rivers = data["rivers"]

    for name in TARGETS:
        segs = [list(r["p"]) for r in rivers if r.get("n") == name]
        if len(segs) < 2:
            print("%s：只有 %d 段，无需连接" % (name, len(segs)))
            continue
        segs.sort(key=len, reverse=True)
        chain = segs[0]
        rest = segs[1:]
        joined = 0
        while rest:
            best = None
            for i, s in enumerate(rest):
                for end in (0, 1):
                    cand = s if end == 0 else s[::-1]
                    gap = d(chain[-1], cand[0])
                    if gap > MAX_GAP:
                        continue
                    h1 = heading(chain, True)
                    h2 = heading(cand, False)
                    ang = math.degrees(math.acos(max(-1.0, min(1.0, h1[0] * h2[0] + h1[1] * h2[1]))))
                    if ang > MAX_ANGLE:
                        continue
                    if best is None or gap < best[0]:
                        best = (gap, i, cand)
            if best is None:
                break
            gap, i, cand = best
            chain = chain + bridge(chain[-1], cand[0]) + cand
            rest.pop(i)
            joined += 1
            print("  %s 接上一段：缺口 %.2f°" % (name, gap))
        if joined:
            # 用合并后的链替换原有分段（保留一条，其余删掉）
            idx = [k for k, r in enumerate(rivers) if r.get("n") == name]
            rivers[idx[0]]["p"] = chain
            for k in sorted(idx[1:], reverse=True):
                rivers.pop(k)
            print("%s：接了 %d 段，合并成 %d 点" % (name, joined, len(chain)))

    HYDRO.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    print("完成")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
