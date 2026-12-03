# -*- coding: utf-8 -*-
"""分析 ridelog.csv（调试版默认记录）：定位"抖/拖影"是帧率、相机跟随、还是挂接问题。

用法：python tools/analyze_ridelog.py [csv路径]
默认：%APPDATA%\\Godot\\app_userdata\\秦末 209BC\\ridelog.csv

判断：
  1) 帧间隔 —— 抖动大 = 渲染/配置层
  2) 相机相对玩家的向量 —— 正常几乎恒定；逐帧来回摆（方向反转多/长度变化大）= 相机与玩家不同步
  3) 骑乘时 玩家<->鞍座 距离 —— 应恒定；跳 = 骑手挂接不稳
"""
import os
import sys

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass


def default_csv() -> str:
    appdata = os.environ.get("APPDATA", "")
    return os.path.join(appdata, "Godot", "app_userdata", "秦末 209BC", "ridelog.csv")


def load(path: str):
    rows = []
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        f.readline()
        for line in f:
            p = line.strip().split(",")
            if len(p) < 11:
                continue
            try:
                rows.append([float(x) for x in p])
            except ValueError:
                continue
    return rows


def stats(name: str, values) -> None:
    if not values:
        print("  %s: 无样本" % name)
        return
    vs = sorted(values)
    med = vs[len(vs) // 2]
    p99 = vs[min(len(vs) - 1, int(len(vs) * 0.99))]
    print("  %s: 中位 %.2f，99分位 %.2f，最大 %.2f" % (name, med, p99, vs[-1]))


def reversals(vectors) -> int:
    n = 0
    for i in range(1, len(vectors)):
        ax, ay, az = vectors[i - 1]
        bx, by, bz = vectors[i]
        la = (ax * ax + ay * ay + az * az) ** 0.5
        lb = (bx * bx + by * by + bz * bz) ** 0.5
        if la > 1e-5 and lb > 1e-5:
            dot = (ax * bx + ay * by + az * bz) / (la * lb)
            if dot < -0.3:
                n += 1
    return n


def analyze(label: str, rows) -> None:
    if len(rows) < 20:
        print("== %s：样本太少（%d 帧）==" % (label, len(rows)))
        return
    print("== %s：%d 帧 ==" % (label, len(rows)))
    dts = [(rows[i][0] - rows[i - 1][0]) / 1000.0 for i in range(1, len(rows))]
    stats("帧间隔(ms)", dts)
    if dts:
        med = sorted(dts)[len(dts) // 2]
        print("  等效帧率 ≈ %.0f fps" % (1000.0 / med if med > 0 else 0))

    rel = [(r[4] - r[1], r[5] - r[2], r[6] - r[3]) for r in rows]
    lens = [(v[0] ** 2 + v[1] ** 2 + v[2] ** 2) ** 0.5 for v in rel[1:]]
    stats("相机<->玩家 距离(m)", lens)
    print("  相机相对向量的方向反转次数: %d（正常应接近 0）" % reversals(rel[1:]))

    seat = []
    for r in rows:
        if r[10] > 0.1:
            dx, dy, dz = r[7] - r[1], r[8] - r[2], r[9] - r[3]
            seat.append((dx * dx + dy * dy + dz * dz) ** 0.5)
    if seat:
        stats("玩家<->鞍座 距离(m)", seat)


def main() -> None:
    path = sys.argv[1] if len(sys.argv) > 1 else default_csv()
    if not os.path.exists(path):
        sys.exit("找不到 %s —— 先正常开一次游戏（调试版自动记录），走一段、骑一段再退出" % path)
    rows = load(path)
    if not rows:
        sys.exit("CSV 是空的：%s" % path)
    print("文件: %s（%d 行）" % (path, len(rows)))
    analyze("步行/静止", [r for r in rows if r[10] <= 0.1])
    analyze("骑乘（马速>0.1）", [r for r in rows if r[10] > 0.1])


if __name__ == "__main__":
    main()
