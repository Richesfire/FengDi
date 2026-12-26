extends SceneTree
## bake_weather.py 负责可重复的数值生成。这里只把线性噪声保存为引擎原生纹理。
const FOLDER := "res://assets/weather/"
const SIDE := 96

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		push_error("请用 tools/art/bake_weather.py 调用")
		quit(2)
		return
	var cloud := FileAccess.get_file_as_bytes(args[0].path_join("cloud.bin"))
	var field := FileAccess.get_file_as_bytes(args[0].path_join("field.bin"))
	var erosion := FileAccess.get_file_as_bytes(args[0].path_join("erosion.bin"))
	if cloud.size() != SIDE * SIDE * SIDE or field.size() != 4*1024*1024 or erosion.size() != field.size():
		push_error("天气数据尺寸错误")
		quit(1)
		return
	# 无界面构建时没有 GPU 回读，把体素按 Z 顺序直接存成单通道 Image。
	var volume := Image.create_from_data(SIDE,SIDE*SIDE,false,Image.FORMAT_R8,cloud)
	var map := Image.create_from_data(1024,1024,false,Image.FORMAT_RGBA8,field)
	map.generate_mipmaps()
	var atlas := ImageTexture.create_from_image(map)
	var relief := Image.create_from_data(1024,1024,false,Image.FORMAT_RGBA8,erosion)
	relief.generate_mipmaps()
	var result := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FOLDER))
	if result == OK:
		result = ResourceSaver.save(volume,FOLDER+"cumulus.res",ResourceSaver.FLAG_COMPRESS)
	if result == OK:
		result = ResourceSaver.save(atlas,FOLDER+"weather.res",ResourceSaver.FLAG_COMPRESS)
	if result == OK:
		result = ResourceSaver.save(ImageTexture.create_from_image(relief),FOLDER+"erosion.res",ResourceSaver.FLAG_COMPRESS)
	if result != OK:
		push_error("天气资源写入失败 %s" % error_string(result))
	quit(int(result != OK))
