extends SceneTree
## 离线烘焙基准：直接建一张 920x570 的画布，量"整屏烘完要多久"。
## 用法：godot --headless --script res://tools/bake_bench.gd

const Diagnostics := preload("res://scripts/debug/world_diagnostics.gd")
const WorldPackage := preload("res://scripts/core/world_package.gd")
var bench: Diagnostics


func _initialize() -> void:
	if not WorldPackage.restore():
		quit(1)
		return
	var flags := {"--bakebench": true}
	for arg in OS.get_cmdline_user_args():
		flags[arg] = true
	bench = Diagnostics.new(flags)


func _process(_delta: float) -> bool:
	if bench != null and bench.benchmarking():
		bench.poll_benchmark(self)
	return false
