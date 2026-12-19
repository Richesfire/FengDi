extends RefCounted
## Git 中分卷保存的世界栅格。用户已有的本地数据优先，导出游戏仍使用外置 data。
const DIR := "res://world_data/"
const FILES := [
	"raw/dem.bin", "raw/dem2k.bin", "raw/dem_map.bin", "raw/dem_map_lo.bin",
	"raw/land_mask.bin", "generated/landform_id.bin", "generated/map_color.bin",
	"generated/map_shade.bin", "generated/region_guanzhong_300m.bin", "generated/region_taihang_300m.bin",
]


static func restore() -> bool:
	if not OS.has_feature("editor"):
		return true
	var manifest: Dictionary = {}
	for rel: String in FILES:
		var path := ProjectSettings.globalize_path("res://data/" + rel)
		if FileAccess.file_exists(path):
			continue
		if manifest.is_empty():
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIR + "manifest.json"))
			if not data is Dictionary or data.size() != FILES.size():
				push_error("缺少世界数据清单，请检查 game/world_data。")
				return false
			manifest = data
		if not manifest.get(rel) is Dictionary or not _unpack(path, manifest[rel]):
			push_error("无法恢复 " + rel + "，请检查分卷完整性和可用空间。")
			return false
		print("[世界数据] ", rel)
	return true


static func _unpack(path: String, entry: Dictionary) -> bool:
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK:
		return false
	var tmp := path + ".%d.tmp" % OS.get_process_id()
	var out := FileAccess.open(tmp, FileAccess.WRITE)
	if not out:
		return false
	var valid := _write_parts(out, path.get_file().get_basename(), entry)
	out.close()
	if valid and not FileAccess.file_exists(path) and DirAccess.rename_absolute(tmp, path) == OK:
		return true
	DirAccess.remove_absolute(tmp)
	return valid and FileAccess.file_exists(path)


static func _write_parts(out: FileAccess, base: String, entry: Dictionary) -> bool:
	if not entry.get("parts") is Array or entry.parts.is_empty():
		return false
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	for i in entry.parts.size():
		var part: Variant = entry.parts[i]
		var name := "%s.%02d.gz" % [base, i]
		if not part is Dictionary or part.get("file") != name:
			return false
		var size := int(part.get("bytes", 0))
		if size <= 0 or size > 33554432:
			return false
		var bytes := FileAccess.get_file_as_bytes(DIR + name).decompress(size, FileAccess.COMPRESSION_GZIP)
		var hash := HashingContext.new()
		hash.start(HashingContext.HASH_SHA256)
		hash.update(bytes)
		if bytes.size() != size or hash.finish().hex_encode() != part.get("sha256"):
			push_error("损坏的世界数据分卷 " + name)
			return false
		digest.update(bytes)
		if not out.store_buffer(bytes):
			return false
	out.flush()
	return out.get_error() == OK and out.get_position() == entry.get("bytes") and digest.finish().hex_encode() == entry.get("sha256")
