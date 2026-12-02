extends Node3D
## 沙盒专用：支持 `--shot=路径@延迟秒` 截图（不依赖世界的 main.gd）

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			var spec := a.substr(7)
			var parts := spec.split("@")
			var path := parts[0]
			var delay := float(parts[1]) if parts.size() > 1 else 2.0
			await get_tree().create_timer(delay).timeout
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			img.save_png(path)
			print("[沙盒截图] ", path)
			get_tree().quit()
