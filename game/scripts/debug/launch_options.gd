extends RefCounted
## 主场景只在启动时解析一次命令行。调试相机与舆图预览共享同一组参数。
var center := Vector2(INF, INF)
var up := 0.0          # --up=米：把出生点抬高，调试看水面/地形用
var fresh := false
var soul := false
var shot := ""
var shot_delay := 3.0
var shots: Array = []
var preview_args: Array = []
var citypanel := ""
var sitepanel := ""
var countypanel := ""
var mapcenter := Vector2(INF, INF)
var mapzoom := 0.0
var sheet := ""        # --sheet=char|troops|bag：开局直接打开整页界面（调试截图用）
var yaw := INF
var air := 0.0
var air_y := 0.0
var pitch := 0.0
var hour := -1.0
var demtest := PackedStringArray()
var argv: PackedStringArray = []   # `--` 之后的用户参数：启动时取一次
var flags := {}                    # 上面参数的集合，避免逐帧 OS.get_cmdline_user_args()


func parse(atlas, args: PackedStringArray) -> void:
	argv = args
	flags = {}
	for a in argv:
		flags[a] = true
		if a.begins_with("--at="):
			var p := a.substr(5).split(",")
			if p.size() >= 2:
				center = Vector2(float(p[0]), float(p[1]))
			if p.size() >= 3:
				up = float(p[2])
		elif a == "--fresh":
			fresh = true
		elif a == "--soul":
			soul = true
		elif a.begins_with("--pitch="):
			pitch = float(a.substr(8))
		elif a.begins_with("--shot="):
			shot = a.substr(7)
		elif a.begins_with("--shotdelay="):
			shot_delay = float(a.substr(12))
		elif a.begins_with("--mapcenter="):
			var mc := a.substr(12).split(",")
			if mc.size() == 2:
				mapcenter = Vector2(float(mc[0]), float(mc[1]))
		elif a.begins_with("--citypanel="):
			citypanel = a.substr(12)
		elif a.begins_with("--sitepanel="):
			sitepanel = a.substr(12)
		elif a.begins_with("--countypanel="):
			countypanel = a.substr(14)
		elif a.begins_with("--preview="):
			var pp := a.substr(10).split(",")
			if pp.size() == 5:
				preview_args = [float(pp[0]), float(pp[1]), float(pp[2]), int(pp[3]), pp[4]]
		elif a.begins_with("--shots="):
			for item in a.substr(8).split("|", false):
				var bits := item.split("@")
				if bits.size() == 2:
					shots.append([bits[0], float(bits[1])])
		elif a.begins_with("--mapzoom="):
			mapzoom = float(a.substr(10))
		elif a.begins_with("--sheet="):
			sheet = a.substr(8)
		elif a.begins_with("--dbgdetail="):
			atlas._detail_dbg = int(a.substr(12))
		elif a.begins_with("--yaw="):
			yaw = float(a.substr(6))
		elif a.begins_with("--air="):
			air = float(a.substr(6))
		elif a.begins_with("--hour="):
			hour = float(a.substr(7))
		elif a.begins_with("--demtest="):
			demtest = a.substr(10).split(",")
		elif a.begins_with("--pan="):
			var pp := a.substr(6).split(",")
			if pp.size() == 2:
				atlas._pan_test = Vector2(float(pp[0]), float(pp[1]))
		elif a.begins_with("--zoomto="):
			atlas._zoom_test = float(a.substr(9))
