@tool
extends EditorExportPlugin
## 仅在编辑器导出可执行程序时运行。路径取自本次导出对话框，支持另存到新目录。
const Package := preload("res://scripts/core/world_package.gd")
const Landforms := preload("res://scripts/terrain/landform_db.gd")
const FILTERS := "res://addons/fengdi_export/data_rules.json"
const MANIFESTS := {"generated/city_assets.json":"city", "generated/tree_assets.json":"trees"}
const REQUIRED := ["generated/water_network.bin", "generated/settlements.json",
		"generated/relief_fixes.json", "generated/troops.json", "generated/equipment.json",
		"generated/prices.json", "world_borders.json", "starting_loadouts.json", "town_services.json", "field_troops.json",
		"textures/ground_atlas.png", "textures/ground_normal.png", "textures/tree_atlas.png",
		"textures/cn_city_atlas.png", "textures/bark_leaf_atlas.png", "textures/grass_sheet.png",
		"textures/grass_sheet_arid.png", "textures/grass_sheet_south.png", "textures/grass_sheet2.png",
		"raw/mountain_features.json", "raw/cities.json", "raw/counties_han.json", "raw/sites_han.json",
		"raw/world_settlements.json", "water_overrides.json"]
var _rules: Dictionary
var _source: String
var _files := {}
var _updates := {}
var _written := 0


func _get_name() -> String:
	return "FengDiExternalData"


func _supports_platform(platform: EditorExportPlatform) -> bool:
	return platform.get_os_name() == "Windows"


func _export_begin(features: PackedStringArray, _debug: bool, path: String, _flags: int) -> void:
	# Windows 嵌入 PCK 时，Godot 4.8 传入同目录的 .tmp，结束时才改成 .exe。
	path = path.replace("\\", "/")
	if "windows" not in features or path.get_extension().to_lower() not in ["exe", "tmp"]:
		return
	var exe := path if path.is_absolute_path() else "res://".path_join(path)
	var target := ProjectSettings.globalize_path(exe).simplify_path().get_base_dir().path_join("data")
	var problem := prepare(target)
	if not problem.is_empty():
		get_export_platform().add_message(EditorExportPlatform.EXPORT_MESSAGE_ERROR, "锋镝数据", problem)
		push_error("试玩包不完整，请勿分发。", problem)
	else:
		print("[锋镝导出] 核验 %d 个文件，更新 %d 个 → %s" % [_files.size(), _written, target])


func prepare(target: String) -> String:
	_files.clear()
	_updates.clear()
	_written = 0
	_source = ProjectSettings.globalize_path("res://data").simplify_path()
	target = target.replace("\\", "/").simplify_path().trim_suffix("/")
	var src := _source.to_lower() + "/"
	var dst := target.to_lower() + "/"
	if not target.is_absolute_path() or dst.begins_with(src) or src.begins_with(dst):
		return "请将游戏导出到工程 data 目录之外。"
	var rules = JSON.parse_string(FileAccess.get_file_as_string(FILTERS))
	for key in ["retired", "directories", "files", "suffixes", "infixes"]:
		if not rules is Dictionary or not rules.get(key) is Array:
			return "发布过滤规则无法读取：" + FILTERS
	_rules = rules
	if not Package.restore():
		return "无法从 world_data 恢复地形或地图，请检查源文件。"
	var problem := _scan(_source, "", true)
	if not problem.is_empty():
		return problem
	for rel in Package.FILES + REQUIRED + MANIFESTS.keys():
		if not _files.has(rel):
			return "缺少运行数据：" + rel
	problem = _check_world()
	if not problem.is_empty():
		return problem
	for rel in MANIFESTS:
		problem = _manifest(rel, MANIFESTS[rel])
		if not problem.is_empty():
			return problem
	# 在动已有文件之前先查整棵目录，避免混入旧开发数据或跟随目录链接。
	if DirAccess.dir_exists_absolute(target):
		problem = _scan(target, "", false)
		if not problem.is_empty():
			return problem
	for rel in _files:
		problem = _copy(rel, target.path_join(rel))
		if not problem.is_empty():
			return problem
	return ""


func _check_world() -> String:
	var water := FileAccess.open(_files["generated/water_network.bin"], FileAccess.READ)
	if water.get_buffer(4).get_string_from_ascii() != "WRN1":
		return "河网文件头错误。"
	water.seek(8)
	var segments := water.get_32()
	if segments < 1 or water.get_length() != 20 + segments * 28:
		return "河网数据不完整。"
	var fixes = JSON.parse_string(FileAccess.get_file_as_string(_files["generated/relief_fixes.json"]))
	for rel in Package.FILES:
		if not rel.ends_with("_300m.bin"):
			continue
		if not _files.has(rel + ".json") or not fixes is Dictionary or not fixes.get(rel.get_file()) is Dictionary:
			return "缺少区域高程描述或修正记录：" + rel
		var shape = JSON.parse_string(FileAccess.get_file_as_string(_files[rel + ".json"]))
		if not shape is Dictionary or not shape.get("w") is float or not shape.get("h") is float \
				or FileAccess.open(_files[rel], FileAccess.READ).get_length() != 2 * shape.w * shape.h \
				or FileAccess.get_sha256(_files[rel]) != fixes[rel.get_file()].get("sha256"):
			return "区域高程与修正记录不一致：" + rel
	var profiles := {}
	var id_pattern := RegEx.create_from_string('(?m)^id\\s*=\\s*"([^"]+)"')
	for rel: String in _files:
		if not rel.begins_with("biomes/") or not rel.ends_with(".tres"):
			continue
		var match_id := id_pattern.search(FileAccess.get_file_as_string(_files[rel]))
		if not match_id or profiles.has(match_id.get_string(1)):
			return "地貌名称缺失或重复：" + rel
		profiles[match_id.get_string(1)] = true
	for id in Landforms.PROFILES.values():
		if not profiles.has(id):
			return "缺少地貌配置：" + str(id)
	return ""


func _skip(rel: String) -> bool:
	var lower := rel.to_lower()
	var leaf := lower.get_file()
	if lower in _rules.retired or leaf in _rules.files or leaf in _rules.directories:
		return true
	for suffix in _rules.suffixes:
		if leaf.ends_with(suffix):
			return true
	for marker in _rules.infixes:
		if leaf.contains(marker):
			return true
	return false


func _scan(root: String, rel: String, source: bool) -> String:
	var path := root.path_join(rel)
	var dir := DirAccess.open(path)
	if not dir or dir.is_link(path.trim_suffix("/")):
		return "无法安全访问目录：" + path
	dir.include_hidden = true
	for name in dir.get_directories():
		var child := rel.path_join(name)
		if source and _skip(child):
			continue
		if dir.is_link(name):
			return "发布目录含链接：" + child
		var problem := _scan(root, child, source)
		if not problem.is_empty():
			return problem
	for name in dir.get_files():
		var child := rel.path_join(name)
		if source and _skip(child):
			continue
		if dir.is_link(name):
			return "发布文件为链接：" + child
		if not source:
			if not _files.has(child):
				return "目标 data 存在额外文件，请另选空目录：" + child
			continue
		var file := path.path_join(name)
		var input := FileAccess.open(file, FileAccess.READ)
		if not input or input.get_length() == 0:
			return "数据为空或无法打开：" + child
		if name.ends_with(".json") and JSON.parse_string(input.get_as_text()) == null:
			return "数据格式错误：" + child
		_files[child] = file
	return ""


## 模型列表使用实际可用的模型名。只改发布副本，保留源文件。
func _manifest(rel: String, folder: String) -> String:
	var data = JSON.parse_string(FileAccess.get_file_as_string(_files[rel]))
	if not data is Dictionary or not data.get("files") is Array:
		return "模型清单无法读取：" + rel
	var names: Array[String] = []
	for file in DirAccess.get_files_at("res://assets/" + folder):
		if file.ends_with(".glb") or (folder == "trees" and file.ends_with(".gltf")):
			names.append(file.get_basename() if folder == "city" else file)
	if names.is_empty():
		return "模型目录为空：" + folder
	var listed := {}
	for item in data.files:
		if not item is String or item not in names:
			return "清单引用的模型不存在：" + str(item)
		listed[item] = true
	if listed.size() != names.size() or data.files.size() != names.size():
		names.sort()
		data.files = names
		_updates[rel] = JSON.stringify(data, " ", false).to_utf8_buffer()
	return ""


func _copy(rel: String, dest: String) -> String:
	if DirAccess.make_dir_recursive_absolute(dest.get_base_dir()) != OK:
		return "无法创建目录：" + dest.get_base_dir()
	var sum: String
	if _updates.has(rel):
		var hash := HashingContext.new()
		hash.start(HashingContext.HASH_SHA256)
		hash.update(_updates[rel])
		sum = hash.finish().hex_encode()
	else:
		sum = FileAccess.get_sha256(_files[rel])
	if sum.is_empty():
		return "读取失败：" + rel
	if FileAccess.file_exists(dest) and FileAccess.get_sha256(dest) == sum:
		return ""
	var tmp := dest + ".%d.%d.tmp" % [OS.get_process_id(), Time.get_ticks_usec()]
	var ok: bool
	if _updates.has(rel):
		var out := FileAccess.open(tmp, FileAccess.WRITE)
		if not out:
			return "无法写入：" + dest
		ok = out.store_buffer(_updates[rel])
		out.close()
	else:
		ok = DirAccess.copy_absolute(_files[rel], tmp) == OK
	if not ok or FileAccess.get_sha256(tmp) != sum or DirAccess.rename_absolute(tmp, dest) != OK:
		if FileAccess.file_exists(tmp):
			DirAccess.remove_absolute(tmp)
		return "复制或核验失败：" + dest
	_written += 1
	return ""
