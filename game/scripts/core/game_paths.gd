extends RefCounted
## 编辑器直接读取工程数据。发布版只从可执行文件旁的 data 取外置大文件。
static func data_root() -> String:
	if OS.has_feature("editor"):
		return "res://data"
	# 导出后：exe 同级的 data/
	var exe_dir: String = OS.get_executable_path().get_base_dir()
	return exe_dir.path_join("data")


## 用法：GP.d("raw/dem2k.bin")、GP.d("textures/ground_atlas.png")
static func d(rel: String) -> String:
	var local: String = "res://data".path_join(rel)
	if FileAccess.file_exists(local) or ResourceLoader.exists(local):
		return local
	return data_root().path_join(rel)
