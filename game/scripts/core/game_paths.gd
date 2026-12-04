extends RefCounted
## 数据文件路径解析：编辑器里读 res://data，导出后读"exe 同级 data 目录"。
##
## 这样 exe 里不用内嵌 500+ MB 的地形/地图数据；发布时把 game/data 整个目录
## 拷到 exe 旁边即可（tools/check_export_data.py 会检查引用是否齐全）。


static func data_root() -> String:
	# 编辑器 / 未打包：res://data 存在
	if FileAccess.file_exists("res://project.godot") or DirAccess.dir_exists_absolute("res://data"):
		return "res://data"
	# 导出后：exe 同级的 data/
	var exe_dir: String = OS.get_executable_path().get_base_dir()
	return exe_dir.path_join("data")


## 用法：GP.d("raw/dem2k.bin")、GP.d("textures/ground_atlas.png")
static func d(rel: String) -> String:
	var local: String = "res://data".path_join(rel)
	if FileAccess.file_exists(local):
		return local
	return data_root().path_join(rel)
