# -*- coding: utf-8 -*-
"""分析 --ridelog 记录的骑乘数据（判断抖动来源）。

用法：python tools/analyze_ridelog.py [csv路径]
默认读：%APPDATA%\\Godot\\app_userdata\\秦末 209BC\\ridelog.csv

输出：
  - 帧率与帧间隔抖动（render fps 是否稳定）
  - 相机/玩家每帧位移的"反向次数"（越大越像抖动）
  - 鞍座与玩家相对距离的变化（骑手是否在鞍座上跳）
"""
import os
import sys


def default_csv() -> str:
    appdata = os.environ.get("APPDATA", "")
    return os.path.join(appdata, "Godot", "app_userdata", "秦末 209BC", "ridelog.csv")


def load(path: str):
    rows = []
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        header = f.readline()
        for line in f:
            p = line.strip().split(",")
            if len(p) < 11:
                continue
            try:
                rows.append([float(x) for x in p])
            except ValueError:
                continue
    return rows


def main() -> None:
    path = sys.argv[1] if len(sys.argv) > 1 else default_csv()
    if not os.path.exists(path):
        sys.exit("找不到 %s（先跑 --ridelog 并骑一段）" % path)
    rows = load(path)
    if len(rows) < 30:
        sys.exit("样本太少：%d 帧" % len(rows))

    # 帧间隔
    dts = [(rows[i][0] - rows[i - 1][0]) / 1e6 for i in range(1, len(rows))]
    dts.sort()
    med = dts[len(dts) // 2]
    fps = 1.0 / med if med > 0 else 0.0
    worst = dts[int(len(dts) * 0.99)] if dts else 0.0
    print("样本 %d 帧" % len(rows))
    print("帧间隔中位数 %.2f ms → 约 %.0f fps；99 分位 %.2f ms" % (med * 1000, fps, worst * 1000))

    # 相机逐帧位移 + 方向反转次数
    def reversals(idx0: int) -> int:
        vecs = []
        for i in range(1, len(rows)):
            a = rows[i - 1][idx0:idx0 + 3]
            b = rows[i][idx0:idx0 + 3]
            vecs.append((b[0] - a[0], b[1] - a[1], b[2] - a[2]))
        n = 0
        for i in range(1, len(vecs)):
            ax, ay, az = vecs[i - 1]
            bx, by, bz = vecs[i]
            dot = ax * bx + ay * by + az * bz
            la = (ax * ax + ay * ay + az * az) ** 0.5
            lb = (bx * bx + by * by + bz * bz) ** 0.5
            if la > 1e-4 and lb > 1e-4 and dot / (la * lb) < -0.3:
                n += 1
        return n

    cam_rev = reversals(4)     # cx,cy,cz
    pl_rev = reversals(1)      # px,py,pz
    print("方向反转次数：相机 %d，玩家 %d（同一段位移里来回摆的次数，越高越抖）" % (cam_rev, pl_rev))

    # 鞍座与玩家相对距离
    dists = []
    for r in rows[1:]:
        dx, dy, dz = r[7] - r[1], r[8] - r[2], r[9] - r[3]
        dists.append((dx * dx + dy * dy + dz * dz) ** 0.5)
    if dists:
        dmin, dmax = min(dists), max(dists)
        avg = sum(dists) / len(dists)
        print("玩家↔鞍座距离：平均 %.3f m，范围 %.3f ~ %.3f m（跨度大=骑手在鞍座上跳）"
              % (avg, dmin, dmax))

    speed = [r[10] for r in rows[1:]]
    if speed:
        print("马速：平均 %.1f，最大 %.1f m/s" % (sum(speed) / len(speed), max(speed)))


if __name__ == "__main__":
    main()
