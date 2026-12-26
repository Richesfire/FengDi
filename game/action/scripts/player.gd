extends CharacterBody3D
const Sounds := preload("res://action/scripts/sound_events.gd")
const Keys := preload("res://scripts/input/bindings.gd")

## 主世界显式启用。独立动作场景保留原来的死亡流程。
signal defeated
signal world_hit(amount: float)
signal loadout_input(kind: String)
signal world_practice(skill: String)
signal weapon_practice(style: String)
const Loadout := preload("res://action/scripts/loadout_motion.gd")
var loadout: Loadout
var _base_damage := 25.0
var _world_defense := 1.0
var _world_stride := 1.0
var world_ui_blocked := false:
	set(value):
		if value and not world_ui_blocked and is_node_ready():
			release_world_controls()
			if is_instance_valid(focus_hud):
				focus_hud.clear()
		world_ui_blocked = value
var enable_world_defeat := false
var world_handles_interact := false
var _defeated := false

@onready var _guard_recoil := preload("res://action/scripts/guard_recoil.gd").new()

const CharacterMotion = preload("res://action/scripts/character_motion.gd")

const HitBlood = preload("res://action/scripts/hit_blood.gd")

const Blade := preload("res://action/scripts/blade_trace.gd")
const MeleeCycle := preload("res://action/scripts/melee_cycle.gd")
var melee := MeleeCycle.new()
var _gesture_time := 0.0
var _manual_guard := false
const GUARD_HOLD_SECONDS := 1.0
var _guard_hold_left := -1.0
const MOUNT_FACING := 0.819152 # 正前方左右各 35 度
const DISMOUNT_PITCH := -0.92
const Technique := preload("res://action/scripts/combat_technique.gd")
@onready var technique := Technique.new()
@onready var _aim_modifier := preload("res://action/scripts/combat_aim.gd").new()
@onready var _seat_modifier := preload("res://action/scripts/rider_seat.gd").new()
var crouching := false
var _knock := Vector3.ZERO
var _stand_height := 0.0
var _stand_y := 0.0
var _stand_check := PhysicsShapeQueryParameters3D.new()
@onready var _body: CollisionShape3D = $BodyCollision
const GESTURE_SECONDS := 0.135
const BlockRules = preload("res://action/scripts/block_rules.gd")

# ============================================================
# 玩家控制器 —— 上半身(战斗) / 下半身(移动) 分层状态机
#   move_sm:  走路/待机的全身基底（下半身用它持续走路）
#   attack_sm: 攻击/格挡/受击/死亡（只覆盖上半身，通过混合权重控制）
# ============================================================

# ---------- 节点引用 ----------
@onready var animation_tree = $AnimationTree
@onready var move_sm = null
@onready var attack_sm = null

# 攻击时上半身混合权重（0=全身走路，1=上半身全部切换为攻击动作）
var combat_upper_blend: float = 0.0
# 攻击俯仰：平滑跟随镜头俯仰，避免蓄力/攻击/收招瞬间脊柱俯仰跳变
var aim_pitch: float = 0.0
# 举剑/收剑时的俯仰过渡（分别与举剑、收剑动画时长同步）
var raise_pitch_from: float = 0.0
var raise_pitch_t: float = 0.0
var raise_pitch_dur: float = 0.001
var recover_pitch_from: float = 0.0
var recover_pitch_t: float = 0.0
var recover_pitch_dur: float = 0.001
# body_blend(Blend2) 节点：用于动态开关上半身骨骼遮罩
var blend_node = null
# 当前是否有移动输入（决定下半身播移动动画还是举剑动画）
var is_moving: bool = false
var _moving_right: bool = false   # 当前移动方向是否偏屏幕右（用于右挥击第14帧决定是否转身）
var _moving_left: bool = false    # 当前移动方向是否偏屏幕左（用于左挥击第14帧决定是否转身）
@export var camera_pivot: Node3D
@export var camera_3d: Camera3D
@export var cam_default_marker: Marker3D
@export var cam_hold_marker: Marker3D
@export var cam_ride_marker: Marker3D   # 左侧骑乘机位
@export var cam_ride_hold_marker: Marker3D   # 左侧按住 ~ 的观察机位
@export var cam_ride_marker_right: Marker3D   # 右侧骑乘机位（main 里的偏移）
@export var cam_ride_hold_marker_right: Marker3D   # 右侧观察机位
@onready var weapon_area: Area3D = $CharacterRig/character/ren/Skeleton3D/WeaponSocket/Weapon/WeaponArea
@onready var weapon_hitbox: CollisionShape3D = $CharacterRig/character/ren/Skeleton3D/WeaponSocket/Weapon/WeaponArea/WeaponHitbox
@onready var skeleton: Skeleton3D = $CharacterRig/character/ren/Skeleton3D

# ---------- 移动参数 ----------
@export var walk_speed: float = 3.0
@export var run_speed: float = 6.0
@export var jump_velocity: float = 4.29  # 起跳初速度（匹配 jump 动画：1帧起跳→22帧落地，滞空约0.875s）
@export var jump_interval: float = 1.5  # 两次跳跃之间的间隔
@export var body_rotation_speed: float = 3
@export var clash_stall_time: float = 0.25
@export var combo_mid_start_ratio: float = 0.25
@export var spine_bone_name: String = "Spine"
@export var chest_bone_name: String = "Chest"

# ---------- 摄像机 ----------
@export var cam_transition_speed: float = 6.0
const CAM_PITCH_MIN: float = -1.6   # 镜头俯仰下限（低头）
const CAM_PITCH_MAX: float = 0.8     # 镜头俯仰上限（抬头）—— 攻击俯仰的限幅与之同步

# ---------- 战斗参数 ----------
@export var max_health: float = 100.0
@export var attack_cooldown: float = 0.1
@export var combo_transition: AnimationNodeStateMachineTransition = null

# ---------- 运行时状态 ----------
var health: float
var _health_bar: ProgressBar = null
var _weapon_damage: float = 25.0
var _hit_stun: float = 0.0
var _held_attack_during_stun := false
var _interrupted_raise := ""
var _held_guard_during_stun := false

func is_hit_stunned() -> bool:
	return _hit_stun > 0.0

var _resolved_swings := {}  # Attacker ID -> last swing that hit or was blocked.
@export_group("Block feedback")
@export_range(0.0, 2.0) var block_camera_gain := 0.8
@export_range(0.0, 2.0) var block_body_gain := 1.0
@export_range(-60.0, 0.0) var block_volume_db := -9.0
@export_group("")
var _kick := Vector2.ZERO
var _recoil := Vector2.ZERO
var _ring: AudioStreamWAV
var _sound: AudioStreamPlayer

var _cam_shake_time: float = 0.0
var _cam_shake_amp: float = 0.0
var can_attack: bool = true
var attack_gen := 0  # 同一刀的武器、身体、格挡接触共用一个编号。
var is_charging: bool = false
var is_blocking: bool = false
var is_attacking: bool = false
var _rebound: Tween
var _blocked_attack_gen: int = -1
var current_attack: String = ""
var block_dir: String = ""
var attack_buffered: bool = false   # 挥砍/冷却期间按左键 → 缓冲下一刀（举刀）
var lmb_held: bool = false          # 左键是否按住（缓冲刀要先举刀，松手再挥刀）
var is_recovering: bool = false     # 正在播放"收招"动画（保持上身权重=1，收招才显示）
var _lateral_attack_phase: int = 0      # 右挥击下身阶段：0=正常 / 1=朝右（举刀+挥刀前段）/ 2=朝左（第14帧后）
var is_block_recovering: bool = false  # 正在播格挡收招（松开右键后）——此期间按左键可立刻打断接举剑
var mouse_move_delta: Vector2 = Vector2.ZERO
var last_mouse_relative: Vector2 = Vector2.ZERO  # 最近一次鼠标移动（原始值），用于格挡方向判定，避免用到攻击残留
var was_moving: bool = false                     # 上一帧是否在移动（用于捕获「停止瞬间」的朝向）
var was_in_combat: bool = false                  # 上一帧是否在攻击/格挡（用于捕获「攻击结束瞬间」的朝向）
var attack_started_moving: bool = false          # 本次攻击是「移动中起手」的 → 全程下半身走移动动画
var jump_vel: Vector3 = Vector3.ZERO             # 起跳那一刻的水平速度（空中保持惯性）
var jump_cool: float = 0.0                       # 跳跃冷却（两次跳跃间隔）
var idle_face_yaw: float = 0.0                   # 停止瞬间上身朝向；停止后下身朝它平滑回正
var aim_yaw: float = 0.0                         # 上身瞄准 yaw（平滑后的，起停不跳变）
var attack_dir: AttackDir = AttackDir.THRUST  # 保留的上次攻击方向（默认「下」/前刺）；鼠标不动就保持不变
var block_dir_keep: String = "down"           # 保留的上次格挡方向（默认「下」）；鼠标不动就保持不变

enum AttackDir { LEFT, RIGHT, UP, THRUST }

const ATTACK_DIR_NAMES = {
	AttackDir.LEFT: "left",
	AttackDir.RIGHT: "right",
	AttackDir.UP: "up",
	AttackDir.THRUST: "thrust",
}

# 骑乘左右劈：攻击状态机里的状态名 → 骑乘专用动画名（地面动作用 "s_" + 状态名）
const RIDE_ATTACK_SWAP := {}
var _attack_anim_nodes: Dictionary = {}
var _attack_sm_node: AnimationNodeStateMachine = null
var _release_pending: bool = false
var _charge_clip: String = ""
var _charging_combo: bool:
	get: return is_charging and melee.clip.begins_with("attack_combo_raise_")
# 右挥击的转身时机（按动画帧）：
# 挥刀 22 帧 → 第 14 帧开始下身朝左；收刀 8 帧 → 第 5 帧恢复
const LATERAL_SWING_TURN_T := 14.0 / 22.0
const LATERAL_RECOVER_RESTORE_T := 5.0 / 8.0

# ---------- 摄像机平滑切换 ----------
var cam_target: Vector3 = Vector3.ZERO
var is_holding_cam: bool = false
var cam_lock: bool = false   # 按住 ~ 或松开后镜头回归期间：身体/上身不跟随镜头
var cam_returning: bool = false   # 松开 ~ 后镜头角度/位置正在回归按住前的状态
var saved_cam_yaw: float = 0.0    # 按下 ~ 时的镜头 yaw（松开后回到这里）
var saved_cam_pitch: float = 0.0  # 按下 ~ 时的镜头 pitch
var saved_body_pitch: float = 0.0 # 按下 ~ 时的身体俯仰（按住期间锁定）

var cam_yaw: float = 0.0
var cam_pitch: float = 0.0
var spine_bone_idx: int = -1
var chest_bone_idx: int = -1
var body_target_yaw: float = 0.0
var frozen_move_yaw: float = 0.0
var head_world_yaw: float = 0.0
var is_walking: bool = false
var default_fov: float = 75.0
var _look_scale := Vector2(0.002, 0.002)
var last_anim_state: String = ""
var initialized: bool = false
var has_weapon: bool = true

# ---------- 骑乘 ----------
var riding: bool = false            # 是否正在骑乘
var mount_horse: Node3D = null      # 当前骑的马（group "horse"）
var _mount_base_anim: StringName = &"mount"   # 本次使用的上马动画（mount_left/mount_right，旧资源回退 mount）
var _ride_side: int = 1             # 当前鞍座侧：+1 Seat / -1 SeatRight
var _ride_state_nodes: Dictionary = {}   # 右侧骑乘切到镜像 Hips 的 ride_*
const RIDE_STATES := ["ride_walk", "ride_trot", "ride_canter", "ride_gallop"]
var is_mounting: bool = false       # 正播上马动画（全身）
var is_dismounting: bool = false    # 正播下马动画（倒放，此期间人物不受控）
var _saved_layer: int = 1           # 骑乘时保存玩家的碰撞层/掩码，下马还原
var _saved_mask: int = 1
signal mount_chosen(horse: Node3D)
var allow_horse_wheel := false
var horse_wheel_pending := false
var town_prompt := ""
var town_subject := ""
var field_subject := ""
var world_subject := ""
var world_prop: Node3D
const FocusHUD := preload("res://scripts/ui/hud/focus_hud.gd")
var focus_hud: FocusHUD
var world_interact_hint := ""  # 主世界实体交互与上马共用同一条提示。独立动作场景保持为空。
@export var mount_prompt: Label               # 交互动作文字，键帽和对象名由 FocusHUD 排版
@export var ride_offset: Vector3 = Vector3.ZERO   # 骑乘落点相对鞍座的偏移（X左右 / Y高低 / Z前后，随马朝向旋转）
@export var ride_twist_speed: float = 6.0         # 扭转过渡/回正速度
@export var ride_combat_blend: float = 12.0       # 骑乘时攻击/非攻击混合速度（越小越慢）
@export_group("骑乘瞄准·左右劈")
@export var ride_aim_right_min_deg: float = 70.0  # 左右劈·右侧：最小角（>此角进入右区）
@export var ride_aim_right_max_deg: float = 100.0 # 左右劈·右侧：最大角
@export var ride_aim_left_min_deg: float = 70.0   # 左右劈·左侧：最小角（<-此角进入左区）
@export var ride_aim_left_max_deg: float = 100.0  # 左右劈·左侧：最大角
@export_group("骑乘瞄准·上劈")
@export var ride_aim_up_right_min_deg: float = 15.0  # 上劈·右侧：最小角
@export var ride_aim_up_right_max_deg: float = 90.0  # 上劈·右侧：最大角
@export var ride_aim_up_left_min_deg: float = 15.0   # 上劈·左侧：最小角
@export var ride_aim_up_left_max_deg: float = 90.0   # 上劈·左侧：最大角
@export_group("骑乘瞄准·下刺")
@export var ride_aim_thrust_right_min_deg: float = 0.0  # 下刺·右侧：最小角
@export var ride_aim_thrust_right_max_deg: float = 60.0  # 下刺·右侧：最大角
@export var ride_aim_thrust_left_min_deg: float = 15.0   # 下刺·左侧：最小角
@export var ride_aim_thrust_left_max_deg: float = 130.0  # 下刺·左侧：最大角
@export_group("骑乘瞄准·通用")
@export var ride_aim_turn_speed: float = 6.0      # 骑乘攻击方向换侧过渡角速度(弧度/秒)：越小越慢；时长=需转角度/此值
@export var ride_aim_front_free_pitch_deg: float = -10.0  # 瞄准俯仰高于此角时取消正前 min 限制（可直接朝正前攻击）
@export var ride_aim_front_free_blend_deg: float = 8.0   # 低于阈值后 min 从 0 渐变到完整值的过渡角度（防止瞬间转向）
var _ride_anchor: Transform3D = Transform3D()     # 当前鞍座（骨骼锚点）世界变换
var _ride_twist: float = 0.0                      # 平滑后的扭转量(-1..1)
var _ride_aim_yaw: float = 0.0                    # 平滑后的骑乘攻击水平角（相对马正前）
var _ride_aim_side: int = 1                       # 当前攻击侧：+1 左 / -1 右（越过中线即切）
var _ride_aim_pitch := 0.0
var _ride_camera_height := INF
# 弹簧骨骼（布娃娃式次级运动）参数
@export var spring_stiffness: float = 200.0
@export var spring_drag: float = 2.0
@export var spring_gravity: float = 0.0
var spring_bones: SpringBoneSimulator3D = null
# —— 调试开关：--turntest 上马后自动左/右各转 5 秒，统计渲染帧的 yaw 跳变 ——
var _turntest := false
var _rv_on := false
var _rv_prev_yaw := 0.0
var _rv_prev_pos := Vector3.ZERO
var _rv_max := 0.0
var _rv_bad := 0
var _rv_n := 0

# ============================================================
## 焦点交给地图、名册或暂停页前，主动松开持续输入。挥击一旦开始仍正常收势。
func release_world_controls() -> void:
	if riding and is_instance_valid(mount_horse):
		mount_horse.halt()
	crouching = false
	technique.stop(true)
	melee.clear_input()
	_manual_guard = false
	_guard_hold_left = -1.0
	_gesture_time = 0.0
	if loadout:
		loadout.interrupt_ranged(true)
	lmb_held = false
	attack_buffered = false
	_held_attack_during_stun = false
	_held_guard_during_stun = false
	_interrupted_raise = ""
	mouse_move_delta = Vector2.ZERO
	last_mouse_relative = Vector2.ZERO
	if is_holding_cam:
		_end_free_look()
	if is_blocking:
		_set_blocking(false)
	if is_charging:
		melee.reset()
		animation_tree.set("parameters/rebound/scale", 1.0)
		_release_pending = false
		_charge_clip = ""
		is_charging = false
		can_attack = true
		_lateral_attack_phase = 0
		if attack_sm:
			attack_sm.start(&"idle_weapon")


func prepared_shot() -> Loadout.Ranged:
	return loadout.ranged if loadout and not is_holding_cam else null


func _ranged_aiming() -> bool:
	return loadout != null and loadout.ranged.phase in ["fetch", "ready", "hold", "release"]


func _end_free_look() -> void:
	is_holding_cam = false
	cam_returning = true
	cam_yaw = saved_cam_yaw
	cam_pitch = saved_cam_pitch
	camera_pivot.rotation = Vector3(cam_pitch, cam_yaw, 0.0)
	cam_target = _cam_base_marker_pos()


func enable_loadout() -> void:
	if loadout != null:
		return
	loadout = Loadout.new()
	loadout.setup(self, skeleton, animation_tree, combo_mid_start_ratio)
	skeleton.move_child(_aim_modifier, -1)
	skeleton.move_child(_seat_modifier, -1)


func apply_equipment(incoming: float, outgoing: float, stride: float) -> void:
	_world_defense = clampf(incoming, 0.01, 1.0)
	_weapon_damage = _base_damage * outgoing
	_world_stride = stride


func kit_ready(allow_switch := false) -> bool:
	var switching: bool = allow_switch and loadout and loadout.action in ["take", "put"] and loadout.ranged.phase == ""
	return not (technique.busy() or _defeated or health <= 0.0 or is_hit_stunned() or is_mounting or is_dismounting or is_attacking \
			or is_charging or is_recovering or is_blocking or _rebound != null or (loadout and loadout.busy() and not switching))


func _ready():
	technique.setup(self, skeleton)
	var capsule := _body.shape as CapsuleShape3D
	_stand_height = capsule.height
	_stand_y = _body.position.y
	_stand_check.shape = capsule
	_stand_check.exclude = [get_rid()]
	_stand_check.collision_mask = Blade.BODY_MASK
	_body.shape = capsule.duplicate()
	if not Sounds.has_listener(self):
		_prepare_clang()
	health = max_health
	_build_health_bar()
	if mount_prompt:
		focus_hud = FocusHUD.new()
		focus_hud.setup(self,mount_prompt)
	if weapon_area:
		_weapon_damage = weapon_area.damage
		_base_damage = _weapon_damage
		weapon_area.area_entered.connect(_on_block_area_entered)
		weapon_area.swept_weapon.connect(_on_weapon_swept)
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	if animation_tree:
		# 树的动作节点会随本角色的战斗姿态切换，不能改到 PackedScene 或另一位角色。
		animation_tree.tree_root = animation_tree.tree_root.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL)
		var library := CharacterMotion.install(animation_tree.get_node(animation_tree.anim_player))
		move_sm = animation_tree.get("parameters/move_state/playback")
		attack_sm = animation_tree.get("parameters/attack_state/playback")
		# 用 tree_root 可靠获取 body_blend(Blend2) 节点（parameters/body_blend 方式可能返回 null）
		var tree = animation_tree.tree_root
		if tree is AnimationNodeBlendTree:
			blend_node = tree.get_node("body_blend")
			if not tree.has_node("rebound"):
				tree.disconnect_node("body_blend", 1)
				tree.add_node("rebound", AnimationNodeTimeScale.new(), Vector2(100, 48))
				tree.connect_node("rebound", 0, "attack_state")
				tree.connect_node("body_blend", 1, "rebound")
			# 运行时给 move 状态机加上马/下马状态，并生成倒放的 mount_rev（不改 .tscn）
			_ensure_mount_states(tree.get_node("move_state"), library)
			if tree.has_node("attack_state"):
				_attack_sm_node = tree.get_node("attack_state") as AnimationNodeStateMachine
				var empty_hit := AnimationNodeAnimation.new()
				empty_hit.animation = &"hit_empty"
				_attack_sm_node.replace_node(&"hit_empty", empty_hit)
				_add_combo_transition(&"hit_empty", &"idle_weapon", 0.10)
				_add_combo_transition(&"idle_weapon", &"hit_empty", 0.10)
				if combo_transition:
					combo_transition.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_DISABLED
				for side: String in ["up", "down", "left", "right"]:
					var start := "block_" + side
					for next: String in ["up", "down", "left", "right"]:
						if next != side:
							_add_combo_transition(start, "block_" + next, 0.11)
						_add_combo_transition(start + "_recover", "block_" + next, 0.09)
					for attack: String in MeleeCycle.DIRECTIONS:
						_add_combo_transition(start + "_recover", "attack_" + attack + "_raise", 0.09)
				_setup_combo_raises(library)
				_disable_block_auto_transitions()
				_setup_ride_attack_anims(tree.get_node("attack_state"))
		print("[player] body_blend 节点 = ", blend_node)
	_guard_recoil.setup(self, skeleton)
	_setup_spring_bones()

	cam_target = cam_default_marker.position
	camera_3d.position = cam_target

	spine_bone_idx = skeleton.find_bone(spine_bone_name)
	chest_bone_idx = skeleton.find_bone(chest_bone_name)
	_aim_modifier.setup(skeleton, spine_bone_idx, chest_bone_idx)
	_seat_modifier.bind(skeleton)

# ============================================================
func _process(delta: float):
	_aim_modifier.reset()
	if loadout:
		loadout.advance(delta)
		var sight := loadout.ranged.sight_weight(loadout.held)
		if sight > 0.0 and not is_holding_cam:
			_aim_modifier.sight(loadout.held, sight, -camera_3d.global_basis.z)
	_update_mount_prompt()
	# 延迟到第一帧再初始化状态机（_ready 时动画树还没准备好）
	if not initialized:
		initialized = true
		animation_tree.set_active(true)
		if move_sm:
			last_anim_state = "idle_weapon" if has_weapon else "idle_empty"
			move_sm.start(StringName(last_anim_state))
		if attack_sm:
			attack_sm.start(&"idle_weapon")
	# 上马/下马动画：全身交给 move 层（关遮罩、上身混合归零），播完自动恢复
	if is_mounting or is_dismounting:
		combat_upper_blend = 0.0
		animation_tree.set("parameters/body_blend/blend_amount", 0.0)
		if blend_node is AnimationNodeBlend2:
			blend_node.filter_enabled = false
		skeleton.clear_bones_global_pose_override()   # 上马/下马期间不写上半身覆盖，避免和上马动画抢姿势
		return
	if riding:
		_apply_ride_twist(delta)
	if riding and _rv_on:
		var dy2: float = rad_to_deg(wrapf(global_rotation.y - _rv_prev_yaw, -PI, PI))
		var dp2: float = (global_position - _rv_prev_pos).length()
		if dp2 < 0.2:                     # 排除上马/落座瞬间的位移帧
			_rv_n += 1
			_rv_max = maxf(_rv_max, absf(dy2))
			if absf(dy2) > 3.0:
				_rv_bad += 1
		_rv_prev_yaw = global_rotation.y
		_rv_prev_pos = global_position
	# 平滑切换上半身加权：战斗中（蓄力/攻击/格挡）上半身切到攻击动作，否则回走路（腾空不算战斗 → 上身继续用跳跃动画）
	var combat_active: bool = is_charging or is_attacking or is_blocking or is_recovering or _ranged_aiming() or _hit_stun > 0.0 or health <= 0
	var blend_spd: float = ride_combat_blend if riding else 8.0   # 骑乘时上下身混合更慢
	if _rebound == null:
		combat_upper_blend = move_toward(combat_upper_blend, 1.0 if combat_active else 0.0, blend_spd * delta)
		animation_tree.set("parameters/body_blend/blend_amount", combat_upper_blend)
	# 战斗中：移动时只让攻击覆盖上半身(下半身走移动动画)；站着不动时关闭遮罩，全身播攻击。
	# 「移动中起的攻击」全程保持遮罩（下半身一直用移动动画），避免攻击结束前停下导致脚跳。
	if not combat_active:
		attack_started_moving = false
	# 骑乘时永远保留上半身遮罩（下半身始终是骑马姿势，不能用地面攻击的全身动作）
	var mask_off: bool = combat_active and not is_moving and not attack_started_moving and not riding
	if blend_node is AnimationNodeBlend2:
		blend_node.filter_enabled = not mask_off
	# 俯仰过渡：收剑 = 与收剑动画同步归零；举剑/挥砍 = 跟随镜头；格挡取消俯仰变化
	var cancel_pitch: bool = is_blocking
	var pitch_target: float = 0.0 if cancel_pitch else cam_pitch
	if is_recovering:
		recover_pitch_t += delta
		aim_pitch = lerpf(recover_pitch_from, 0.0, clampf(recover_pitch_t / recover_pitch_dur, 0.0, 1.0))
	elif is_charging:
		raise_pitch_t += delta
		aim_pitch = lerpf(raise_pitch_from, pitch_target, clampf(raise_pitch_t / raise_pitch_dur, 0.0, 1.0))
	else:
		aim_pitch = lerpf(aim_pitch, pitch_target if combat_active else 0.0, 12.0 * delta)
	# 按住 ~ 时锁定身体俯仰（镜头俯仰不受影响，仍可上下看）
	if is_holding_cam:
		aim_pitch = saved_body_pitch
	var _combat_aim: bool = is_charging or is_attacking or is_blocking or is_recovering or _ranged_aiming()
	_aim_modifier.balance_torso = riding or _combat_aim or is_moving
	if not riding or _combat_aim:
		_update_head_rotation(delta)   # 骑乘时仅在攻击/格挡下用瞄准覆盖(朝镜头)；否则交给弹簧骨骼

# ============================================================
# 上下半身分层的骨骼遮罩已配在 player.tscn 的 body_blend(Blend2) 节点上（见编辑筛选轨道）
# ============================================================
# 同向脉冲合成一次手势。静默窗从最后一格算起，反向滚动立即响应。
const WHEEL_REST_MS := 235
var _wheel_last := -WHEEL_REST_MS
var _wheel_direction := 0


func _wheel_step(direction: int, now: int) -> bool:
	var trigger := direction != _wheel_direction or now - _wheel_last >= WHEEL_REST_MS
	_wheel_direction = direction
	_wheel_last = now
	return trigger


func _try_technique(key: int) -> void:
	if key == KEY_X and technique.stance():
		technique.stop()
		return
	if technique.busy() or is_holding_cam or is_mounting or is_dismounting or health <= 0.0 \
			or is_hit_stunned() or _rebound or is_charging or is_attacking or is_recovering or (loadout and loadout.busy()):
		return
	var item := loadout.current_id if loadout else "w_greatsword_t1"
	var shield := loadout != null and loadout.shield
	var move := ""
	if key == KEY_E and not riding and is_on_floor() and not crouching:
		move = "bash" if shield and is_blocking else "kick"
	elif key == KEY_X and loadout and not is_blocking and not crouching and (riding or is_on_floor()):
		var motion := combat_velocity()
		move = Technique.available(item, shield, riding, motion.dot(combat_facing()) if riding else motion.length())
	if move.is_empty():
		return
	if technique.begin(move, combat_facing(), item, loadout.rig if loadout else null, shield, _weapon_damage):
		attack_gen += 1
		lmb_held = false
		_guard_recoil.cancel()
		melee.reset()
		_present_melee()


func _tick_technique(delta: float) -> void:
	var before := technique.busy()
	var moving := Input.get_vector("move_left", "move_right", "move_forward", "move_back").length_squared() > 0.01
	var low := crouching and not is_hit_stunned() and is_on_floor() and not riding and not is_mounting and not is_dismounting
	# 头顶有障碍时保持低姿，不能在低顶下直接恢复站立碰撞体。
	if technique.crouch > 0.0 and not low and not riding:
		_stand_check.transform = Transform3D(global_basis, global_position + Vector3.UP * (_stand_y + 0.047))
		low = not get_world_3d().direct_space_state.intersect_shape(_stand_check, 1).is_empty()
	technique.advance(delta, combat_facing(), riding, low, moving)
	var drop := 0.415 * technique.crouch
	var shape := _body.shape as CapsuleShape3D
	if not is_equal_approx(shape.height, _stand_height - drop):
		shape.height = _stand_height - drop
		_body.position.y = _stand_y - drop * 0.5
	if before and not technique.busy() and _manual_guard and not world_ui_blocked:
		_set_blocking(true)


func stagger(direction: Vector3, kick: bool) -> void:
	if not riding and health > 0.0:
		_hit_stun = maxf(_hit_stun, 0.59 if kick else 0.49)
		_knock = direction * (3.2 if kick else 2.4)


func set_gameplay(fov: float, sensitivity: float, invert_y: bool) -> void:
	default_fov = clampf(fov, 55.0, 95.0)
	_look_scale = 0.002 * clampf(sensitivity, 0.2, 3.0) * Vector2(1.0, -1.0 if invert_y else 1.0)
	if camera_3d and not Keys.held("sprint"):
		camera_3d.fov = default_fov


func _look(relative: Vector2) -> void:
	# 视角偏好只影响观察，出招手势继续使用原始鼠标位移。
	cam_yaw -= relative.x * _look_scale.x
	cam_pitch = clampf(cam_pitch - relative.y * _look_scale.y, CAM_PITCH_MIN, CAM_PITCH_MAX)
	camera_pivot.rotation = Vector3(cam_pitch, cam_yaw, 0.0)


func _input(event: InputEvent):
	if _defeated or world_ui_blocked:
		return
	if event is InputEventKey and not event.echo:
		if Keys.code(event) == KEY_Z:
			crouching = event.pressed and not riding and not is_mounting and not is_dismounting and not technique.busy()
			return
		if event.pressed and Keys.code(event) in [KEY_E, KEY_X]:
			_try_technique(Keys.code(event))
			get_viewport().set_input_as_handled()
			return
	# 只在按下时采一次方向。盾击、受击与弹刀结束后仍沿用这个方向。
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed \
			and not (_manual_guard or _held_guard_during_stun) and not (loadout and loadout.held in Loadout.Ranged.TYPES):
		_guard_hold_left = -1.0
		if last_mouse_relative.length() > 1.0 and not (loadout and loadout.unarmed()):
			var chosen: String = ATTACK_DIR_NAMES[_judge_mouse_dir(last_mouse_relative)]
			block_dir_keep = "down" if chosen == "thrust" else chosen
	if technique.busy() and event is InputEventMouseButton:
		if technique.stance() and event.pressed:
			# 退出架势的这次按下继续交给下方普通攻击或格挡处理。
			technique.stop()
		else:
			if event.button_index == MOUSE_BUTTON_RIGHT:
				_manual_guard = event.pressed
			return
	if loadout != null:
		if event is InputEventKey and event.pressed and not event.echo and Keys.code(event) in [KEY_BACKSLASH, KEY_R, KEY_G]:
			loadout_input.emit({KEY_BACKSLASH:"stow", KEY_R:"quiver", KEY_G:"drop_hand"}[Keys.code(event)])
			get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseButton:
			if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				if event.pressed and _wheel_step(event.button_index, Time.get_ticks_msec()):
					loadout_input.emit("next" if event.button_index == MOUSE_BUTTON_WHEEL_UP else "shield")
				get_viewport().set_input_as_handled()
				return
			if loadout.held in Loadout.Ranged.TYPES and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
				if event.button_index == MOUSE_BUTTON_LEFT:
					if event.pressed and kit_ready() and not is_holding_cam:
						loadout_input.emit("ranged")
					elif not event.pressed:
						loadout.ranged.let_go()
				elif event.pressed:
					loadout.interrupt_ranged()
				get_viewport().set_input_as_handled()
				return
			if (event.button_index == MOUSE_BUTTON_LEFT and not loadout.permits_melee()) \
					or (event.button_index == MOUSE_BUTTON_RIGHT and not loadout.permits_guard()):
				if not event.pressed:
					lmb_held = false
				return
	# 下马动画期间人物不受控，但镜头仍然可以转
	if is_dismounting:
		if event is InputEventMouseMotion:
			_look(event.relative)
		return
	if event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed:
		if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		else:
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	# 上/下马：按交互键(F)
	if event.is_action_pressed("interact") and not event.echo:
		if not (world_handles_interact and event is InputEventKey and Keys.code(event) == KEY_F):
			interact_mount()

	if event is InputEventKey and Keys.code(event) == KEY_CAPSLOCK and event.pressed and not event.echo:
		is_walking = not is_walking
		print("移动模式: ", "走路" if is_walking else "跑步")

	if event is InputEventKey and Keys.code(event) == KEY_QUOTELEFT:
		if event.pressed and not event.echo:
			# 自由观察不改变出箭方向。切过去时收回尚未离手的射击，保留弩的已上弦状态。
			if _ranged_aiming():
				loadout.interrupt_ranged()
			is_holding_cam = true
			frozen_move_yaw = head_world_yaw
			saved_cam_yaw = cam_yaw       # 记住按 ~ 前的镜头角度，松开后回归
			saved_cam_pitch = cam_pitch
			saved_body_pitch = aim_pitch   # 锁定身体俯仰在当前值
			cam_returning = false
			cam_target = _cam_hold_marker_pos()
		elif not event.pressed and is_holding_cam:
			_end_free_look()

	if event is InputEventMouseMotion:
		_look(event.relative)

		if not is_holding_cam:
			# 短手势累计细小鼠标样本，反向立即重置，不让早先的镜头移动带偏下一刀。
			var hand: Vector2 = event.relative
			if _gesture_time <= 0.0 or hand.dot(mouse_move_delta) < 0.0 and hand.length_squared() >= 4.0:
				mouse_move_delta = Vector2.ZERO
			mouse_move_delta = (mouse_move_delta * 0.68 + hand).limit_length(64.0)
			last_mouse_relative = mouse_move_delta
			_gesture_time = GESTURE_SECONDS

	if event is InputEventMouseButton and (is_hit_stunned() or health <= 0.0):
		if event.button_index == MOUSE_BUTTON_LEFT:
			_held_attack_during_stun = event.pressed
			if not event.pressed:
				_interrupted_raise = ""
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_held_guard_during_stun = event.pressed
		return

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		lmb_held = event.pressed
		if event.pressed:
			if is_blocking or _manual_guard or _rebound != null:
				return
			if is_attacking or (is_charging and melee.release_pending):
				# 一刀已经松手后，提前按住也能接招。只在按下时取方向，转镜头不会改下一刀。
				attack_buffered = melee.hold_next(ATTACK_DIR_NAMES[_select_attack_dir()])
			elif is_recovering and not is_block_recovering:
				_start_combo_mid_from_recover()
			elif not is_charging:
				_begin_charge()
		elif is_charging or is_attacking:
			_release_attack()

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed == _manual_guard:
			return
		_manual_guard = event.pressed
		# 已出手的预约仍可撤销。按住左键的早期变招沿用原有的直接衔接。
		if not event.pressed and melee.phase == "guard" and not (lmb_held and melee.elapsed < melee.duration):
			_guard_hold_left = GUARD_HOLD_SECONDS
			return
		_set_blocking(event.pressed)

# ============================================================
# 骑乘
# ============================================================
# 画面中心到目标躯干的投影距离，按视口高度归一化。骑乘镜头有额外高度。
func interaction_score(at: Vector3, top := 1.78, radius := 0.16) -> float:
	var camera := camera_3d
	var dist := global_position.distance_to(at)
	if not camera:
		return dist
	var head := at + Vector3.UP * top
	if camera.is_position_behind(head):
		return INF
	var size := camera.get_viewport().get_visible_rect().size
	var center := size * 0.5
	var high := camera.unproject_position(head)
	var low := camera.unproject_position(at + Vector3.UP * 0.75)
	var offset := Geometry2D.get_closest_point_to_segment(center, low, high) - center
	var score := offset.length() / maxf(size.y,1.0)
	return score + dist * 0.009 if score <= radius else INF


func _find_mount_target() -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = INF
	for h in get_tree().get_nodes_in_group("horse"):
		var horse := h as Node3D
		if not (horse.has_method("can_mount") and horse.can_mount(self)):
			continue
		# 必须镜头朝向马匹才能上马
		var to_horse: Vector3 = horse.global_position - global_position
		to_horse.y = 0.0
		if to_horse.length_squared() > 0.0001:
			var view_forward: Vector3 = -Vector3(sin(cam_yaw), 0.0, cos(cam_yaw))
			if camera_3d:
				view_forward = -camera_3d.global_transform.basis.z
				view_forward.y = 0.0
			if view_forward.length_squared() > 0.0001 and view_forward.normalized().dot(to_horse.normalized()) < MOUNT_FACING:
				continue
		var ray := PhysicsRayQueryParameters3D.create(global_position+Vector3.UP*1.25,horse.global_position+Vector3.UP*1.15,
				1,[get_rid(),h.get_rid()])
		if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			continue
		var d := interaction_score(horse.global_position, 1.72)
		if d < best_d:
			best_d = d
			best = {"horse": horse, "side": 0, "score": d}
	return best

## 主世界需要区分短按交互与长按轮盘。独立动作场景仍在按下时交互。
func interact_mount() -> void:
	if technique.busy() or technique.crouch > 0.01 or crouching:
		return
	if _defeated or health <= 0 or is_mounting or is_dismounting or (loadout and loadout.busy()):
		return
	if riding:
		if _can_dismount():
			_dismount()
	else:
		_try_mount()


func _try_mount():
	var target: Dictionary = _find_mount_target()
	if not target.is_empty():
		_mount(target["horse"] as Node3D)

func _can_dismount() -> bool:
	return is_finite(dismount_score())


func dismount_score() -> float:
	if not riding or is_mounting or is_dismounting or not is_instance_valid(mount_horse):
		return INF
	if cam_pitch > DISMOUNT_PITCH or mount_horse.is_rearing() or not mount_horse.is_on_floor():
		return INF
	# 只在停稳或慢步、明确低头时下马。
	if mount_horse._gait_tier > 1 or absf(mount_horse.speed) > mount_horse.walk_speed + 0.05:
		return INF
	# 鞍座、马颈或后背要进入画面中央。和近处行人按同一画面尺度比较。
	var score := INF
	# 侧看时准心在鞍翼、马镫附近，不能只测马背中线。
	for point: Vector3 in [Vector3(0,0,-0.88), Vector3.ZERO, Vector3(0,0,0.78),
			Vector3(0.42,0,0), Vector3(-0.42,0,0)]:
		score = minf(score, interaction_score(mount_horse.to_global(point), 1.70, 0.22))
	# 侧视深俯时镜头支点偏向鞍翼，附近行人的脚可能比鞍座更靠近画面中心。
	# 仅为已进入瞄准范围的坐骑加权，平视时仍然优先和行人交谈。
	return score * lerpf(1.0, 0.45, smoothstep(1.0, 1.23, -cam_pitch))


func _update_mount_prompt() -> void:
	if not is_instance_valid(focus_hud):
		return
	if _defeated or world_ui_blocked or not is_visible_in_tree() or not camera_3d or not camera_3d.current:
		focus_hud.clear()
		return
	if town_prompt != "":
		focus_hud.prompt(town_prompt,town_subject)
	elif world_interact_hint != "":
		focus_hud.prompt(world_interact_hint,world_subject,world_prop if is_instance_valid(world_prop) else null)
	elif field_subject != "":
		focus_hud.prompt("交谈",field_subject)
	elif riding:
		if _can_dismount():
			focus_hud.prompt("下马",mount_horse.get_meta("mount_title","坐骑"))
		else:
			focus_hud.prompt("")
	else:
		var horse: Node3D = null
		if not is_mounting and not is_dismounting and health > 0:
			horse = _find_mount_target().get("horse")
		if horse:
			var hold := allow_horse_wheel and horse_wheel_pending
			focus_hud.prompt("长按换马甲" if hold else "上马",horse.get_meta("mount_title","坐骑"),horse)
		else:
			focus_hud.prompt("")


func report_strike(title: String, amount: float, down: bool, stunned := false, mount := false) -> void:
	if is_instance_valid(focus_hud):
		focus_hud.record(title,amount,down,stunned,mount)


func _mount_anim_for_side(side: int) -> StringName:
	var ap: AnimationPlayer = null
	if animation_tree and animation_tree.anim_player != NodePath(""):
		ap = animation_tree.get_node_or_null(animation_tree.anim_player) as AnimationPlayer
	if ap and ap.has_animation("mount_left"):
		if side < 0 and ap.has_animation("mount_right"):
			return &"mount_right"
		return &"mount_left"
	return &"mount"   # 旧 glb 只有 mount，先回退

func _mount(h: Node3D, side: int = 0):
	# 上下马是全身动作，先退出防守，避免停留计时结束时被骑乘过渡拒绝收势。
	release_world_controls()
	# 有传入侧就用它；否则按玩家在马哪一侧判断（-X=左 / +X=右）
	var approach_side: int = side
	if approach_side == 0:
		var side_dot: float = (global_position - h.global_position).dot(h.global_transform.basis.x.normalized())
		approach_side = 1 if side_dot < 0.0 else -1
	_mount_base_anim = _mount_anim_for_side(approach_side)
	_ride_side = approach_side
	_set_ride_anim_side(_ride_side)
	mount_horse = h
	mount_chosen.emit(h)
	var start_seat: Transform3D = h.rider_anchor(_ride_side) if h.has_method("rider_anchor") else h.global_transform
	global_position = start_seat.origin
	global_rotation = Vector3(0.0, start_seat.basis.get_euler().y, 0.0)
	riding = true                       # 上马动画期间即可控制马
	is_mounting = true
	_lateral_attack_phase = 0
	_moving_right = false
	_moving_left = false
	h.set("has_rider", true)
	h.set("rider", self)
	if weapon_hitbox:
		weapon_hitbox.disabled = true
	if weapon_area:
		weapon_area.monitoring = false
	# 关掉玩家碰撞：否则玩家贴在马身上会互相顶，马的 CharacterBody 每帧被弹开 → 一上马就飘走
	_saved_layer = collision_layer
	_saved_mask = collision_mask
	collision_layer = Blade.RIDER_LAYER
	collision_mask = 0
	if spring_bones:
		spring_bones.set_active(true)   # 上马一开始就开，避免播完瞬间才激活造成抽搐
	_update_riding()
	if move_sm:
		move_sm.start(_mount_base_anim)   # 全身播放对应侧的上马动画
	# 世界暂停时，动作与其结束回调一起暂停，保持鞍座和碰撞状态一致。
	await get_tree().create_timer(_get_anim_length(String(_mount_base_anim), 1.0), not enable_world_defeat).timeout
	# Restore weapon contacts independently of the rider's body collision.
	if weapon_area:
		weapon_area.monitoring = true
	is_mounting = false                  # 播完：下半身保持末帧，上半身恢复常规

func _dismount_last_ground_pos() -> Vector3:
	# 用下马动画最后一帧的脚部世界位置作为最终落点；没有脚骨时退回当前位置
	if skeleton:
		var sum: Vector3 = Vector3.ZERO
		var count: int = 0
		for bone_name in ["LeftFoot", "RightFoot"]:
			var idx: int = skeleton.find_bone(bone_name)
			if idx < 0:
				continue
			sum += skeleton.global_transform * skeleton.get_bone_global_pose(idx).origin
			count += 1
		if count > 0:
			var feet: Vector3 = sum / float(count)
			return Vector3(feet.x, feet.y, feet.z)
	return Vector3(global_position.x, global_position.y, global_position.z)


## 从给定高度向下打射线找地面；打不到就返回基准高度
func _ground_y_at(x: float, z: float, fallback_y: float) -> float:
	var space := get_world_3d().direct_space_state
	if space == null:
		return fallback_y
	var from := Vector3(x, fallback_y + 30.0, z)
	var to := Vector3(x, fallback_y - 400.0, z)
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.exclude = [get_rid()]
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return fallback_y
	return float(hit["position"].y) + 0.05

func _dismount():
	if mount_horse == null:
		return
	release_world_controls()
	is_dismounting = true
	if weapon_area:
		weapon_area.monitoring = false
	mount_horse.set("steer_locked", true)   # 下马动画期间禁止马转向
	# 下马侧按摄像机视角定（左右共用同一骑乘机位，镜头在哪侧就从哪侧下）
	var cam_side: float = 0.0
	if camera_3d:
		cam_side = (camera_3d.global_position - mount_horse.global_position).dot(
			mount_horse.global_transform.basis.x.normalized())
	var dismount_side: int = 1 if cam_side < 0.0 else -1
	_ride_side = dismount_side
	_set_ride_anim_side(_ride_side)
	var dismount_base: StringName = _mount_anim_for_side(dismount_side)
	if move_sm:
		move_sm.start(StringName(String(dismount_base) + "_rev"))   # 倒放同侧下马动画
	await get_tree().create_timer(_get_anim_length(String(dismount_base), 1.0), not enable_world_defeat).timeout
	mount_horse.set("has_rider", false)
	mount_horse.set("rider", null)
	mount_horse.set("steer_locked", false)
	# 停在本次下马动画最后一帧的脚部位置；y 用向下射线求地面（以前写死 0 → 高山上会掉到海平面，
	# 再被 _rescue 拽回出生城，表现就是"下马闪现回上马地点"）
	var land := _dismount_last_ground_pos()
	var base_y: float = mount_horse.global_position.y if mount_horse != null else land.y
	land.y = _ground_y_at(land.x, land.z, base_y)
	global_position = land
	var dismount_yaw: float = global_rotation.y
	global_rotation = Vector3(0.0, dismount_yaw, 0.0)
	velocity = Vector3.ZERO
	mount_horse = null
	riding = false
	_lateral_attack_phase = 0
	_moving_right = false
	_moving_left = false
	collision_layer = _saved_layer
	collision_mask = _saved_mask
	if weapon_area:
		weapon_area.monitoring = true
	if cam_default_marker:
		cam_target = cam_default_marker.position   # 下马回到默认机位
	_ride_twist = 0.0
	_ride_aim_yaw = 0.0
	_ride_aim_side = 1
	_ride_aim_pitch = 0.0
	_mount_base_anim = &"mount"
	_ride_side = 1
	_set_ride_anim_side(1)
	last_anim_state = ""   # 让下马后第一帧重新 travel 到当前移动动画（否则按住移动键不播跑）
	if skeleton:
		skeleton.clear_bones_global_pose_override()
	is_dismounting = false

func _update_riding(delta: float = 0.0):
	if mount_horse == null:
		_seat_modifier.active = false
		riding = false
		return
	var anchor: Transform3D = mount_horse.global_transform
	if mount_horse.has_method("rider_anchor"):
		anchor = mount_horse.rider_anchor(_ride_side)
	# 完整跟随 Seat 骨骼（位置 + 旋转），人物真正绑在马的鞍座骨骼上
	_ride_anchor = anchor * Transform3D(Basis(), ride_offset)
	global_transform = _ride_anchor            # 刚性贴锚点；拖尾交给骨骼/动画
	_seat_modifier.follow(mount_horse, not is_mounting and not is_dismounting, delta)
	if is_mounting:
		# 上马动画期间也跟马走；只暂停步态切换
		if not is_holding_cam:
			var mount_cam: Marker3D = _ride_cam_marker()
			if mount_cam:
				cam_target = _ride_cam_marker_pos(mount_cam)
		velocity = Vector3.ZERO
		return
	# 骑手跟随马匹实际步态的回差，停下时从前倾姿势回到轻骑姿。
	if riding and not is_mounting and not is_dismounting and move_sm:
		var tier: int = mount_horse.rider_gait()
		# 驻足也进入轻骑姿。只在步态改变时发出一次状态切换。
		var want_state: String = RIDE_STATES[clampi(tier - 1, 0, 3)]
		if last_anim_state != want_state:
			move_sm.travel(StringName(want_state))
			last_anim_state = want_state
	# 按住 ~ 时不要每帧覆盖机位（否则 ~ 的悬停机位会被立刻刷回骑乘机位 → 按了没反应）
	if not is_holding_cam:
		var ride_cam: Marker3D = _ride_cam_marker()
		if ride_cam:
			cam_target = _ride_cam_marker_pos(ride_cam)   # 上马动画期间按上马侧；动画结束左右共用同一骑乘机位
	if spring_bones:
		# 只在状态变化时调，别每帧设一次（每帧 set_active 会打断模拟）
		var want_spring: bool = not is_mounting and not is_dismounting
		if spring_bones.active != want_spring:
			spring_bones.set_active(want_spring)   # 骑乘态才开弹簧骨骼
	velocity = Vector3.ZERO

func _setup_spring_bones() -> void:
	# 在玩家骨架下建弹簧骨骼：左右腿 + 脊椎链（骑乘时开启 → 布娃娃式次级滞后）
	if skeleton == null:
		return
	# **次级链默认关掉**（用户 2026-12-12 定）。
	# 实测：上马静立连拍三帧，开弹簧像素差 16（stiffness 200）/ 38（80+延迟激活），
	# 关掉是 1.2–1.8 —— 自激明确来自弹簧链，且"延迟激活"会让它记住错误的静止姿态、更糟。
	# 只有显式传 --spring 才创建模拟器；--springstiff=N 只在该路径下生效。
	var want_spring := false
	for a in OS.get_cmdline_user_args():
		if str(a) == "--spring":
			want_spring = true
	if not want_spring:
		print("[玩家] 次级链（SpringBone）OFF：未创建模拟器（--spring 可开）")
		return
	spring_bones = SpringBoneSimulator3D.new()
	skeleton.add_child(spring_bones)
	var chains := [
		["Chest", "Head"],                 # 躯干：Chest 到 Head（Spine 让给前倾控制）
		["LeftShoulder", "LeftHand"],      # 左臂：肩到手
		["RightShoulder", "RightHand"],    # 右臂：肩到手
		["LeftUpperLeg", "LeftFoot"],      # 左腿：上腿到脚
		["RightUpperLeg", "RightFoot"],    # 右腿：上腿到脚
	]
	spring_bones.set_setting_count(chains.size())
	for i in chains.size():
		spring_bones.set_root_bone_name(i, chains[i][0])
		spring_bones.set_end_bone_name(i, chains[i][1])
		spring_bones.set_extend_end_bone(i, true)
		spring_bones.set_stiffness(i, spring_stiffness)
		spring_bones.set_drag(i, spring_drag)
		spring_bones.set_gravity(i, spring_gravity)
		spring_bones.set_radius(i, 0.02)

	spring_bones.set_active(false)   # 默认关；骑乘时开

func _apply_ride_twist(delta: float) -> void:
	# 骑乘左右转：在【当前动画姿态】基础上叠世界竖直轴(yaw)扭转；平滑过渡、松手回正
	if skeleton == null or mount_horse == null:
		return
	# 攻击/格挡时：不跟马转向、身体朝镜头（交给 _update_head_rotation）
	var aiming: bool = is_charging or is_attacking or is_blocking or is_recovering or _ranged_aiming()
	var turn: float = 0.0 if aiming else mount_horse.rein_direction()
	_ride_twist = move_toward(_ride_twist, turn, ride_twist_speed * delta)
	if not aiming:
		# 收势结束后平滑交还骑姿，避免单帧从侧身跳回马头方向。
		_ride_aim_yaw = move_toward(_ride_aim_yaw, 0.0, ride_aim_turn_speed * delta)
		# 鞍座仰起时髋部仍贴鞍，腰背向前抵消俯仰。攻击、格挡和瞄准继续由战斗系统接管。
		var saddle_pitch := asin(clampf(_ride_anchor.basis.z.normalized().y, -1.0, 1.0))
		var balance := clampf(saddle_pitch * 0.88 + mount_horse.rider_pitch() + _seat_modifier.pitch, -0.82, 0.45)
		_ride_aim_pitch = move_toward(_ride_aim_pitch, balance, ride_aim_turn_speed * delta)
		_aim_modifier.turn = Vector2(_ride_aim_yaw - deg_to_rad(9.0) * _ride_twist, _ride_aim_pitch)


func _add_combo_transition(from_state: StringName, to_state: StringName, fade: float) -> void:
	if _attack_sm_node.has_transition(from_state, to_state):
		return
	var trans := AnimationNodeStateMachineTransition.new()
	trans.xfade_time = fade
	if combo_transition and combo_transition.xfade_curve:
		trans.xfade_curve = combo_transition.xfade_curve
	trans.priority = 20
	trans.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_DISABLED
	_attack_sm_node.add_transition(from_state, to_state, trans)

func _setup_combo_raises(library: AnimationLibrary) -> void:
	var dirs: Array[String] = ["left", "right", "up", "thrust"]
	var fade: float = 0.15
	var idx: int = 0
	for from_dir in dirs:
		for to_dir in dirs:
			var combo_state: StringName = StringName("attack_combo_raise_" + from_dir + "_to_" + to_dir)
			var node := AnimationNodeAnimation.new()
			node.animation = StringName("s_attack_combo_raise_" + from_dir + "_to_" + to_dir)
			_attack_sm_node.add_node(combo_state, node, Vector2(900, 1120 + idx * 70))
			_add_combo_transition(StringName("attack_" + from_dir + "_swing"), combo_state, fade)
			_add_combo_transition(StringName("attack_" + from_dir + "_recover"), combo_state, fade)
			_add_combo_transition(combo_state, StringName("attack_" + to_dir + "_swing"), 0.15)
			_add_combo_transition(combo_state, StringName("attack_" + to_dir + "_raise"), 0.15)
			for block_dir in ["up", "down", "left", "right"]:
				_add_combo_transition(combo_state, StringName("block_" + block_dir), 0.15)
			_add_combo_transition(combo_state, &"hit_empty", 0.15)
			_add_combo_transition(combo_state, &"death", 0.15)
			_add_combo_transition(combo_state, &"idle_weapon", 0.15)
			var mid_state: StringName = StringName("attack_combo_raise_%s_to_%s_mid" % [from_dir, to_dir])
			if CharacterMotion.ensure_mid(library, node.animation, combo_mid_start_ratio):
				var mid_node := AnimationNodeAnimation.new()
				mid_node.animation = StringName(String(node.animation) + "_mid")
				_attack_sm_node.add_node(mid_state, mid_node, Vector2(1500, 900 + idx * 110))
				_add_combo_transition(StringName("attack_" + from_dir + "_recover"), mid_state, 0.15)
				_add_combo_transition(mid_state, StringName("attack_" + to_dir + "_swing"), 0.15)
				_add_combo_transition(mid_state, StringName("attack_" + to_dir + "_raise"), 0.15)
				for block_dir in ["up", "down", "left", "right"]:
					_add_combo_transition(mid_state, StringName("block_" + block_dir), 0.15)
				_add_combo_transition(mid_state, &"hit_empty", 0.15)
				_add_combo_transition(mid_state, &"death", 0.15)
				_add_combo_transition(mid_state, &"idle_weapon", 0.15)
			idx += 1

func _disable_block_auto_transitions() -> void:
	if _attack_sm_node == null:
		return
	for i in _attack_sm_node.get_transition_count():
		var from_name: String = String(_attack_sm_node.get_transition_from(i))
		if from_name.begins_with("block_"):
			_attack_sm_node.get_transition(i).advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_DISABLED

func _setup_ride_attack_anims(sm) -> void:
	_attack_anim_nodes.clear()
	if sm == null:
		return
	for state in RIDE_ATTACK_SWAP:
		if sm.has_node(state):
			var n = sm.get_node(state)
			if n is AnimationNodeAnimation:
				_attack_anim_nodes[state] = n
	print("[player] 骑乘攻击动画节点 = ", _attack_anim_nodes.size())

func _set_ride_attack_anims(use_ride: bool) -> void:
	if _attack_anim_nodes.is_empty():
		return
	var ap: AnimationPlayer = null
	if animation_tree.anim_player != NodePath(""):
		ap = animation_tree.get_node_or_null(animation_tree.anim_player) as AnimationPlayer
	for state in _attack_anim_nodes:
		var node: AnimationNodeAnimation = _attack_anim_nodes[state]
		var anim: StringName = StringName("s_" + String(state))
		if use_ride and RIDE_ATTACK_SWAP.has(state):
			# 表为空（IAS 原版也没有专用骑乘攻击动画）→ 复用地面动画；无此保护会越界
			var ride_anim: StringName = RIDE_ATTACK_SWAP[state]
			if ap == null or ap.has_animation(ride_anim):
				anim = ride_anim
		node.animation = anim

func _ensure_mount_states(machine, library: AnimationLibrary) -> void:
	# 上马基础动画：新资源有 mount_left/right；旧资源回退 mount
	var mount_bases: Array[StringName] = []
	if library.has_animation("mount_left"):
		mount_bases.append(&"mount_left")
		if library.has_animation("mount_right"):
			mount_bases.append(&"mount_right")
	elif library.has_animation("mount"):
		mount_bases.append(&"mount")
	for base in mount_bases:
		CharacterMotion.prepare_mount(library, base)
	if machine == null:
		return
	var state_names: Array[String] = []
	for base in mount_bases:
		state_names.append(String(base))
		state_names.append(String(base) + "_rev")
	for s in state_names:
		if not machine.has_node(s):
			var n := AnimationNodeAnimation.new()
			n.animation = StringName(s)
			machine.add_node(s, n)
	CharacterMotion.prepare_ride(library)
	for s in RIDE_STATES:
		if not machine.has_node(s):
			var n := AnimationNodeAnimation.new()
			n.animation = StringName(s)
			machine.add_node(s, n)
	_ride_state_nodes.clear()
	for s in RIDE_STATES:
		if machine.has_node(s):
			var node := machine.get_node(s) as AnimationNodeAnimation
			if node:
				_ride_state_nodes[s] = node
		var right_name := StringName(s + "_right")
		if library.has_animation(s) and not library.has_animation(right_name):
			library.add_animation(right_name, CharacterMotion.right_ride(library.get_animation(s)))
	# 收缰时提前坐回鞍中，避免急停时仍保持疾驰前倾。
	for from_name in RIDE_STATES:
		for to_name in RIDE_STATES:
			if from_name == to_name:
				continue
			if not machine.has_transition(from_name, to_name):
				var trans := AnimationNodeStateMachineTransition.new()
				trans.xfade_time = 0.18 if to_name == "ride_walk" else 0.25
				trans.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_IMMEDIATE
				machine.add_transition(from_name, to_name, trans)
	# 上马状态 -> 骑乘步态：也加交叉淡化，避免上马结束后姿势瞬移
	for base in mount_bases:
		var from_name: String = String(base)
		if not machine.has_node(from_name):
			continue
		for to_name in RIDE_STATES:
			if not machine.has_transition(from_name, to_name):
				var t2 := AnimationNodeStateMachineTransition.new()
				t2.xfade_time = 0.3
				t2.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_IMMEDIATE
				machine.add_transition(from_name, to_name, t2)
	# 下马倒放状态 -> 地面移动状态：否则下马后 travel 没有路径，下半身会卡在倒放动作
	var foot_states := ["idle_weapon", "walk_forward_weapon", "run_forward_weapon",
		"walk_back_weapon", "run_back_weapon", "jump",
		"idle_empty", "walk_forward_empty", "run_forward_empty",
		"walk_back_empty", "run_back_empty"]
	for base in mount_bases:
		var rev: String = String(base) + "_rev"
		if not machine.has_node(rev):
			continue
		for to_name in foot_states:
			if machine.has_node(to_name) and not machine.has_transition(rev, to_name):
				var t3 := AnimationNodeStateMachineTransition.new()
				t3.xfade_time = 0.2
				t3.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_IMMEDIATE
				machine.add_transition(rev, to_name, t3)

func _set_ride_anim_side(side: int) -> void:
	for s in _ride_state_nodes.keys():
		var node := _ride_state_nodes[s] as AnimationNodeAnimation
		if node == null:
			continue
		node.animation = StringName(String(s) + "_right") if side < 0 else StringName(s)

# ============================================================
func _physics_process(delta: float):
	if _defeated:
		# 只禁止操作。未暂停的世界中仍跟随鞍座，或从空中落回地面。
		if riding:
			_update_riding(delta)
		else:
			velocity.y = -0.2 if is_on_floor() else velocity.y - 9.8 * delta
			move_and_slide()
		_update_camera_follow(delta)
		return
	_tick_technique(delta)
	_tick_melee(delta)
	if is_attacking and not is_blocking:
		if loadout and loadout.unarmed():
			BlockRules.sync_strike(weapon_hitbox, weapon_area, false, 0.0)
			if _strike_live():
				_check_fist()
		else:
			BlockRules.sync_strike(weapon_hitbox, weapon_area, _strike_live(), _weapon_damage)
	if _hit_stun > 0.0:
		_hit_stun = BlockRules.tick_stun(_hit_stun, delta)
		if not is_hit_stunned() and health > 0.0:
			animation_tree.set("parameters/rebound/scale", 1.0)
			can_attack = true
			if not is_dismounting:
				if _held_guard_during_stun:
					_manual_guard = true
					_set_blocking(true)
				elif _held_attack_during_stun:
					lmb_held = true
					_begin_charge(_interrupted_raise, false, true)
			_interrupted_raise = ""
			_held_guard_during_stun = false
			_held_attack_during_stun = false
	if riding:
		_update_riding(delta)
		_update_camera_follow(delta)
		_update_camera(delta)
		return
	_update_movement(delta)
	_update_body_facing(delta)
	move_and_slide()
	# 跟随放在移动之后，避免镜头落后一帧（表现为朝移动反方向偏）
	_update_camera_follow(delta)
	_update_camera(delta)

# ============================================================
func _update_movement(delta: float):
	var input: Vector2 = Vector2.ZERO if world_ui_blocked else Input.get_vector("move_left", "move_right", "move_forward", "move_back")

	if technique.kind in ["kick", "bash"] or (loadout and loadout.ranged.phase == "reload"):
		input = Vector2.ZERO
	var move_yaw: float = frozen_move_yaw if cam_lock else head_world_yaw
	var cam_fwd: Vector3 = Vector3(sin(move_yaw), 0, cos(move_yaw))
	var cam_rgt: Vector3 = Vector3(cos(move_yaw), 0, -sin(move_yaw))
	var world_dir: Vector3 = (cam_fwd * input.y + cam_rgt * input.x).normalized()

	is_moving = input.length() > 0.1
	_moving_right = is_moving and world_dir.dot(cam_rgt) > 0.1
	_moving_left = is_moving and world_dir.dot(cam_rgt) < -0.1
	_update_lateral_attack_phase()   # 按举刀/挥刀/收刀动画帧决定下身朝右还是朝左

	# 非走路模式（未开 CapsLock）下所有移动都跑，含后退（速度与动画都用跑）
	var is_running: bool = not is_walking and technique.crouch < 0.1
	var speed: float = (run_speed if is_running else walk_speed) * _world_stride

	speed *= BlockRules.guard_speed(melee.phase, input) * (1.0 - 0.48 * technique.crouch)
	velocity.x = world_dir.x * speed
	velocity.z = world_dir.z * speed

	jump_cool = maxf(jump_cool - delta, 0.0)
	if is_on_floor():
		if not world_ui_blocked and not is_hit_stunned() and not technique.busy() and not crouching and not (loadout and loadout.ranged.phase == "reload") and Input.is_action_just_pressed("jump") and jump_cool <= 0.0:
			velocity.y = jump_velocity
			jump_cool = jump_interval
			jump_vel = Vector3(velocity.x, 0.0, velocity.z)   # 记住起跳那一刻的水平速度（惯性）
		elif velocity.y <= 0.0:
			velocity.y = -0.2
	else:
		velocity.y -= 9.8 * delta
		# 空中：水平方向只按起跳那一刻，忽略腾空时的输入（有惯性、方向不随空中按键变）
		velocity.x = jump_vel.x
		velocity.z = jump_vel.z
	if is_hit_stunned():
		velocity.x *= BlockRules.STUN_SPEED
		velocity.z *= BlockRules.STUN_SPEED
		velocity += _knock
		_knock = _knock.move_toward(Vector3.ZERO, delta * 10.0)

	# 攻击中下身默认按正常移动朝向；只有「移动方向与攻击方向相同」且挥刀到第14帧后，才转到另一侧
	var turn_to_opposite: bool = _lateral_attack_phase == 2
	var same_dir: bool = false
	if current_attack == "right":
		same_dir = _moving_right
	elif current_attack == "left":
		same_dir = _moving_left

	# 停止瞬间：记住当时上身朝向，之后下身朝它平滑回正、上身保持不变
	if was_moving and not is_moving:
		idle_face_yaw = aim_yaw
	was_moving = is_moving

	var in_combat: bool = technique.busy() or is_charging or is_attacking or is_recovering or is_blocking or _ranged_aiming()
	# 攻击/格挡结束瞬间：以当前实际朝向为准，之后不回正到攻击前
	if was_in_combat and not in_combat:
		idle_face_yaw = rotation.y
	was_in_combat = in_combat

	if not is_on_floor():
		body_target_yaw = move_yaw   # 空中：下身朝镜头（移动键不控制转身）
	elif turn_to_opposite:
		# 同向移动且挥刀到第14帧后：下身转到另一侧（左劈↔右劈镜像）
		var turn_dir: Vector3 = cam_rgt if current_attack == "right" else -cam_rgt
		body_target_yaw = atan2(turn_dir.x, turn_dir.z)
	elif world_dir.length() > 0.1:
		var body_dir: Vector3
		if input.y == 0:
			body_dir = -cam_rgt * input.x
		else:
			body_dir = world_dir if input.y >= 0 else -world_dir
		body_target_yaw = atan2(body_dir.x, body_dir.z)
	elif in_combat:
		# 攻击/格挡中不移动：下身转向瞄准方向（跟着攻击方向转过来）；转向平滑由 _update_body_facing 处理
		body_target_yaw = move_yaw
		idle_face_yaw = move_yaw   # 攻击结束后保持这个朝向，不回正到攻击前
	else:
		# 不移动：下身朝「停止瞬间的朝向」回正（平滑由 _update_body_facing 处理）
		body_target_yaw = idle_face_yaw

	# 基底状态机始终驱动走路（战斗时上半身被攻击层覆盖，下半身仍走路）
	if animation_tree and move_sm:
		var suffix: String = "weapon" if has_weapon else "empty"
		var move_state: String
		var back_state: String = ("run_back_" if not is_walking else "walk_back_") + suffix
		if not is_on_floor() or velocity.y > 0.0:
			move_state = "jump"   # 离地或在上升（起跳当帧）就播跳跃
		elif input.length() < 0.1:
			move_state = "idle_" + suffix
		elif turn_to_opposite:
			# 下身已转到另一侧：同向移动相对身体是后退，否则前进
			move_state = back_state if same_dir else ("run_forward_" if is_running else "walk_forward_") + suffix
		elif input.y > 0.1:
			# 后退：默认跑步后退（走路模式才用走路后退）
			move_state = back_state
		else:
			move_state = ("run_forward_" if is_running else "walk_forward_") + suffix
		if last_anim_state != move_state:
			move_sm.travel(StringName(move_state))
			last_anim_state = move_state

# 地面左右劈下身阶段：0=正常 / 1=正常（举刀~挥刀14帧） / 2=转到另一侧（14帧~收刀5帧）
# 只有「右走右劈 / 左走左劈」才进入 2；反向移动不触发
func _update_lateral_attack_phase() -> void:
	if riding or attack_sm == null or (current_attack != "right" and current_attack != "left"):
		_lateral_attack_phase = 0
		return
	if is_charging:
		_lateral_attack_phase = 1
		return
	var node: StringName = attack_sm.get_current_node()
	var pos: float = attack_sm.get_current_play_position()
	var swing_node: StringName = StringName("attack_" + current_attack + "_swing")
	var recover_node: StringName = StringName("attack_" + current_attack + "_recover")
	var same_dir: bool = _moving_right if current_attack == "right" else _moving_left
	if node == swing_node:
		var swing_len: float = _get_anim_length(String(swing_node), 0.42)
		if pos < swing_len * LATERAL_SWING_TURN_T:
			_lateral_attack_phase = 1
		elif same_dir or _lateral_attack_phase == 2:
			_lateral_attack_phase = 2   # 第14帧后且同向移动：锁存转向另一侧
	elif node == recover_node:
		var recover_len: float = _get_anim_length(String(recover_node), 0.4)
		if pos >= recover_len * LATERAL_RECOVER_RESTORE_T:
			_lateral_attack_phase = 0   # 收刀第5帧：恢复正常
	elif is_attacking or is_recovering:
		pass   # 切换过渡帧：保持当前阶段
	else:
		_lateral_attack_phase = 0

# 上马动画期间用上马侧的镜像机位；动画结束回到左右共用的骑乘机位
func _ride_cam_marker() -> Marker3D:
	if _ride_side < 0 and cam_ride_marker_right:
		return cam_ride_marker_right
	return cam_ride_marker

func _ride_hold_marker() -> Marker3D:
	if _ride_side < 0 and cam_ride_hold_marker_right:
		return cam_ride_hold_marker_right
	return cam_ride_hold_marker

# ============================================================
# 松开 ~ 的归位目标：骑乘回骑乘机位、否则回默认机位
func _ride_cam_marker_pos(m: Marker3D) -> Vector3:
	if m == null:
		return Vector3.ZERO
	if not riding:
		return m.position
	return Vector3(0.0, m.position.y, m.position.z)

func _cam_base_marker_pos() -> Vector3:
	if riding:
		var m: Marker3D = _ride_cam_marker()
		if m:
			return _ride_cam_marker_pos(m)
	return cam_default_marker.position

# 按住 ~ 的观察机位：骑乘用专用 marker，没有配置时回退到步行的 CamHold
func _cam_hold_marker_pos() -> Vector3:
	if riding:
		var m: Marker3D = _ride_hold_marker()
		if m:
			return _ride_cam_marker_pos(m)
	return cam_hold_marker.position


func capture_loadout_view() -> Dictionary:
	# 换装只改手上物和动画。记录当前局部机位，避免投掷武器把镜头推到背后。
	if camera_3d == null:
		return {}
	return {
		"transform": camera_3d.transform,
		"fov": camera_3d.fov,
		"target": cam_target,
		"returning": cam_returning,
	}


func restore_loadout_view(view: Dictionary) -> void:
	if view.is_empty() or camera_3d == null or riding or is_holding_cam:
		return
	var saved := view.get("transform", camera_3d.transform) as Transform3D
	camera_3d.transform = saved
	cam_target = saved.origin
	cam_returning = false
	camera_3d.fov = float(view.get("fov", default_fov))
	camera_3d.h_offset = 0.0
	camera_3d.v_offset = 0.0


func _update_camera(delta: float):
	# 机位只跟随步行、骑乘及主动观察。换武器、取弹和蓄力不改变取景。
	var target := _cam_base_marker_pos() if cam_returning else cam_target
	var smoothing := 1.0 - exp(-cam_transition_speed * delta)
	camera_3d.position = camera_3d.position.lerp(target, smoothing)
	if camera_3d.position.distance_squared_to(target) < 0.000025:
		camera_3d.position = target
		cam_returning = false
	# ③ 回归那段不锁身体；只有按住 ~ 时才锁
	cam_lock = is_holding_cam
	var target_fov: float = 25.0 if Keys.held("sprint") else default_fov
	camera_3d.fov = lerpf(camera_3d.fov, target_fov, 1.0 - exp(-10.0 * delta))
	if _cam_shake_time > 0.0:
		_cam_shake_time = maxf(_cam_shake_time - delta, 0.0)
		var t := 1.0 - _cam_shake_time / 0.18
		var pulse := sin(t * 9.0) * exp(-4.8 * t) * (1.0 - t)
		_recoil = _kick * pulse * _cam_shake_amp
		camera_3d.h_offset = _recoil.x * block_camera_gain
		camera_3d.v_offset = _recoil.y * block_camera_gain
	else:
		_recoil = Vector2.ZERO
		camera_3d.h_offset = 0.0
		camera_3d.v_offset = 0.0

func _update_camera_follow(delta := 0.0):
	var base: Vector3 = global_position
	if riding:
		base = _ride_anchor.origin
		# 仅滤掉马背相对马体的短促颠簸，上坡、起跳和水平位移仍逐帧跟随。
		var ground: float = mount_horse.global_position.y
		var height := base.y - ground
		if delta > 0.0 and is_finite(_ride_camera_height):
			height = lerpf(_ride_camera_height, height, 1.0 - exp(-9.0 * delta))
		_ride_camera_height = height
		base.y = ground + height
		if skeleton:
			var hips: int = skeleton.find_bone("Hips")
			if hips >= 0:
				var hips_world: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(hips).origin
				base.x = hips_world.x
				base.z = hips_world.z
	else:
		_ride_camera_height = INF
	camera_pivot.global_position = base + Vector3(0, 1.6 - 0.37 * technique.crouch, 0)

func _update_body_facing(delta: float):
	var angle_diff: float = abs(wrapf(cam_yaw - rotation.y, -PI, PI))
	var t: float = clampf(angle_diff / deg_to_rad(30.0), 0.0, 1.0)
	var speed: float = lerpf(body_rotation_speed, 30.0, t)
	rotation.y = lerp_angle(rotation.y, body_target_yaw, clampf(speed * delta, 0.0, 1.0))

func _update_head_rotation(delta: float):
	if not riding and (technique.busy() or (loadout and loadout.ranged.phase == "reload")):
		skeleton.clear_bones_global_pose_override()
		return
	head_world_yaw = cam_yaw
	if spine_bone_idx < 0:
		return

	# 死亡：上半身完全交给动画（优先于瞄准，避免俯仰残留盖住死亡姿势）
	if health <= 0:
		if not riding:
			skeleton.clear_bones_global_pose_override()
		return

	var aiming: bool = is_charging or is_attacking or is_blocking or is_recovering or _ranged_aiming()
	# 瞄准 yaw 每帧都更新（战斗时也跟镜头），否则攻击结束瞬间 aim_yaw 还是旧值会把上身拽回去
	# 站定(未移动/未战斗)时上身不朝镜头——即使按住 ~ 也保持原朝向
	var aim_target: float
	if riding:
		aim_target = rotation.y
	elif is_moving or aiming:
		aim_target = frozen_move_yaw if cam_lock else cam_yaw
	else:
		aim_target = idle_face_yaw
	if is_moving or aiming or cam_lock or riding:
		aim_yaw = aim_target   # 骑乘：只跟马身朝向（镜头不影响人物转向）；其余同原
	else:
		aim_yaw = lerp_angle(aim_yaw, aim_target, 10.0 * delta)   # 停下回正：平滑

	# 蓄力/攻击/格挡/收招，或俯仰还没归零：上身左右转由代码控制（朝镜头瞄准）+ 平滑俯仰弯曲
	if aiming or absf(aim_pitch) > 0.001:
		_apply_aim_bend(aim_pitch, delta)
		return

	# 非战斗：上身朝瞄准方向（移动时=镜头；停止后=停止瞬间的朝向）
	if not riding:
		skeleton.clear_bones_global_pose_override()   # 骑乘时保留骑乘覆盖，瞄准叠加在其上
	var upper_yaw: float = aim_yaw
	# 归一化到最短角，避免 cam_yaw 无界累加导致差值绕多圈、腰部扭成麻花
	var delta_yaw: float = wrapf(upper_yaw - rotation.y, -PI, PI)
	if not riding:
		_aim_modifier.turn = Vector2(delta_yaw, 0.0)


func _apply_aim_bend(aim: float, delta: float):
	if not riding:
		skeleton.clear_bones_global_pose_override()
	# 上身朝向瞄准方向：yaw 用「世界空间左乘」（不依赖骨骼局部轴），避免按 A/D 时上身左右晃动
	var upper_yaw: float = frozen_move_yaw if cam_lock else cam_yaw
	# 同样归一化到最短角，避免腰部扭成麻花
	var dy: float = wrapf(upper_yaw - rotation.y, -PI, PI)
	if riding:
		# 骑乘：水平攻击角限制（左右劈/上劈/下刺各自独立）
		# 换侧判定：越过中线（马正前 dy=0）即切到另一侧
		# 只在挥刀动画期间锁死攻击侧；举刀/收刀阶段允许换侧
		var attack_locked: bool = is_attacking
		if not attack_locked:
			# Godot: +yaw = 左、-yaw = 右。side=+1 表示正角(左)侧，-1 表示负角(右)侧
			if _ride_aim_side > 0 and dy < 0.0:
				_ride_aim_side = -1
			elif _ride_aim_side < 0 and dy > 0.0:
				_ride_aim_side = 1
		# 瞄准抬得够高时刃已离开马身，取消正前死区（允许直接朝马头正前挥/刺）
		# 低于阈值时用 min 缩放做过渡，避免从无限制切到有限制时瞬间转向
		var front_min_scale: float = _ride_front_min_scale(aim)
		var target: float = _clamp_ride_aim(dy, _ride_aim_side, front_min_scale)
		# 举刀、换侧和改变攻击方向都从当前朝向进入，横跨中线时走马头前方。
		var step := maxf(ride_aim_turn_speed, 0.001) * delta
		_ride_aim_yaw = move_toward(_ride_aim_yaw, target, step)
		dy = _ride_aim_yaw
	if is_blocking:
		dy -= _recoil.x * 3.5 * block_body_gain
		aim += _recoil.y * 3.0 * block_body_gain
	aim = clampf(aim, CAM_PITCH_MIN, CAM_PITCH_MAX)
	if riding:
		_ride_aim_pitch = aim
	# 骑乘与步战都在动画求值后处理，不在腰椎上叠加持久的整段瞄准旋转。
	_aim_modifier.turn = Vector2(dy, aim)

# 骑乘一次攻击开始时锁定攻击侧：左攻击=左侧，右攻击=右侧；上/下按当前镜头侧
func _lock_ride_aim_side() -> void:
	if not riding:
		return
	# 只锁住举剑结束/挥剑第一帧时镜头所在的侧；
	# 不要按 current_attack 的左/右劈方向强制把侧改回上马侧
	var upper_yaw: float = frozen_move_yaw if cam_lock else cam_yaw
	var dy: float = wrapf(upper_yaw - rotation.y, -PI, PI)
	var new_side: int = 1 if dy >= 0.0 else -1
	_ride_aim_side = new_side

# 骑乘攻击的水平角限制（相对马正前方，正=左、负=右）
# 左右劈 / 上劈 / 下刺各自独立；格挡沿用左右劈的限幅
func _clamp_ride_aim(delta_yaw: float, side: int, front_min_scale: float = 1.0) -> float:
	var dir: String = "" if is_blocking else current_attack
	var lim: Vector2 = _ride_aim_limits(dir, side, front_min_scale)
	return clampf(delta_yaw, lim.x, lim.y)

# 正前 min 限制的缩放：高于阈值=0（无限制）；低于阈值后按 blend 角度从 0 渐变到 1
func _ride_front_min_scale(pitch: float) -> float:
	var thr: float = deg_to_rad(ride_aim_front_free_pitch_deg)
	if pitch >= thr:
		return 0.0
	var band: float = deg_to_rad(maxf(ride_aim_front_free_blend_deg, 0.001))
	return clampf((thr - pitch) / band, 0.0, 1.0)

func _ride_aim_limits(dir: String, side: int, front_min_scale: float = 1.0) -> Vector2:
	var lo: float = ride_aim_left_min_deg
	var hi: float = ride_aim_left_max_deg
	if dir == "up":
		lo = ride_aim_up_left_min_deg
		hi = ride_aim_up_left_max_deg
	elif dir == "thrust":
		lo = ride_aim_thrust_left_min_deg
		hi = ride_aim_thrust_left_max_deg
	if side < 0:
		lo = ride_aim_right_min_deg
		hi = ride_aim_right_max_deg
		if dir == "up":
			lo = ride_aim_up_right_min_deg
			hi = ride_aim_up_right_max_deg
		elif dir == "thrust":
			lo = ride_aim_thrust_right_min_deg
			hi = ride_aim_thrust_right_max_deg
	lo *= clampf(front_min_scale, 0.0, 1.0)   # 0=正前无限制；1=完整 min
	# 左侧为正角区间，右侧为负角区间
	if side > 0:
		return Vector2(deg_to_rad(lo), deg_to_rad(hi))
	return Vector2(-deg_to_rad(hi), -deg_to_rad(lo))

# ============================================================
# 战斗逻辑
# ============================================================
# 只约束进攻。盾防仍按原来的四向鼠标判定。
func _select_attack_dir(forced: String = "") -> AttackDir:
	if loadout and loadout.thrust_only():
		if forced == "up":
			return AttackDir.UP
		if forced == "thrust" or forced == "down":
			return AttackDir.THRUST
		if forced.is_empty() and absf(mouse_move_delta.y) > 2.0:
			return AttackDir.UP if mouse_move_delta.y < 0.0 else AttackDir.THRUST
		# 纯横移、轻微抖动沿用上次合法方向。由剑类横向切入时用默认下刺。
		return AttackDir.UP if attack_dir == AttackDir.UP else AttackDir.THRUST
	match forced:
		"left": return AttackDir.LEFT
		"right": return AttackDir.RIGHT
		"up": return AttackDir.UP
		"thrust": return AttackDir.THRUST
	return _judge_mouse_dir(mouse_move_delta) if mouse_move_delta.length() > 2.0 else attack_dir


func _style() -> String:
	if loadout == null:
		return "back"
	return Loadout.Profile.style(loadout.current_id, loadout.shield) if loadout.current_id != "" else "empty"


func _start_combo_mid_from_recover() -> bool:
	if melee.phase != "recover" or is_hit_stunned() or health <= 0.0:
		return false
	attack_dir = _select_attack_dir()
	melee.begin(ATTACK_DIR_NAMES[attack_dir], _style(), true, true)
	_present_melee()
	return true


func _begin_charge(forced_name: String = "", combo := false, hard_start := false) -> void:
	if loadout and not loadout.permits_melee():
		return
	if _defeated or is_hit_stunned() or health <= 0.0 or is_attacking or is_blocking or is_mounting or is_dismounting:
		return
	attack_dir = _select_attack_dir(forced_name)
	melee.rate = Loadout.Profile.rate(loadout.current_id) if loadout else 1.0
	melee.begin(ATTACK_DIR_NAMES[attack_dir], _style(), combo)
	_present_melee(hard_start)


func _release_attack() -> void:
	if is_blocking or health <= 0.0 or technique.busy():
		return
	melee.release()
	attack_buffered = melee.has_followup()
	_release_pending = melee.release_pending


func _tick_melee(delta: float) -> void:
	if _gesture_time > 0.0:
		_gesture_time -= delta
		if _gesture_time <= 0.0:
			mouse_move_delta = Vector2.ZERO
			last_mouse_relative = Vector2.ZERO
	if _rebound != null or _hit_stun > 0.0 or health <= 0.0:
		return
	# 演武场和手动输入都从同一个队列进下一刀。
	if attack_buffered and not melee.has_followup() and lmb_held and melee.phase == "swing":
		melee.queue(ATTACK_DIR_NAMES[_select_attack_dir()])
	if melee.advance(delta):
		_present_melee()
	if _guard_hold_left >= 0.0 and melee.phase == "guard" and not _manual_guard:
		# 须等举防结束才计时，过渡和提前松键都不吃掉这 1 秒。
		if melee.elapsed < melee.duration:
			return
		if attack_sm and (String(attack_sm.get_current_node()) != melee.clip or \
				attack_sm.get_current_play_position() + 0.0001 < attack_sm.get_current_length()):
			return
		_guard_hold_left -= delta
		if _guard_hold_left <= 0.000001:
			_guard_hold_left = -1.0
			_set_blocking(false)


func _present_melee(hard_start := false) -> void:
	if melee.phase != "guard":
		_guard_hold_left = -1.0
	is_charging = melee.phase == "raise"
	is_attacking = melee.phase == "swing"
	is_blocking = melee.phase == "guard"
	is_recovering = melee.phase in ["recover", "lower"]
	is_block_recovering = melee.phase == "lower"
	block_dir = melee.guard
	_release_pending = melee.release_pending
	attack_buffered = melee.has_followup()
	can_attack = not is_attacking
	_charge_clip = ""
	if melee.phase in ["raise", "swing"]:
		current_attack = melee.direction
		attack_dir = _select_attack_dir(current_attack)
	if is_charging:
		_lateral_attack_phase = 0
		_charge_clip = melee.clip
		if melee.clip.ends_with("_mid"):
			_charge_clip = loadout.clip_for(melee.clip) if loadout else "s_" + melee.clip
		attack_started_moving = is_moving or not is_on_floor()
		raise_pitch_from = aim_pitch
		raise_pitch_dur = melee.duration
		raise_pitch_t = 0.0
	elif is_attacking:
		attack_gen += 1
		Sounds.swing(self, melee.style, current_attack)
		_lock_ride_aim_side()
		weapon_area.attack_dir = current_attack
		mouse_move_delta = Vector2.ZERO
		last_mouse_relative = Vector2.ZERO
		_gesture_time = 0.0
	elif is_recovering:
		recover_pitch_from = aim_pitch
		recover_pitch_dur = melee.duration
		recover_pitch_t = 0.0
	elif is_blocking:
		_lateral_attack_phase = 0
		attack_started_moving = is_moving or not is_on_floor()
	BlockRules.sync_strike(weapon_hitbox, weapon_area, is_blocking and not (loadout and loadout.unarmed()), 0.0)
	if not attack_sm:
		return
	var speed := 1.0
	if melee.duration > 0.0:
		speed = _get_anim_length(melee.clip, melee.duration) / melee.duration
	animation_tree.set("parameters/rebound/scale", speed)
	var target := StringName(melee.clip)
	var cur := String(attack_sm.get_current_node())
	if hard_start or cur == "" or cur == melee.clip or cur == "idle_weapon":
		attack_sm.start(target)
	else:
		attack_sm.travel(target)


func _judge_mouse_dir(motion: Vector2) -> AttackDir:
	var ax: float = abs(motion.x)
	var ay: float = abs(motion.y)
	if ax > ay:
		return AttackDir.RIGHT if motion.x > 0 else AttackDir.LEFT
	else:
		return AttackDir.THRUST if motion.y > 0 else AttackDir.UP




func _get_anim_length(clip: String, fallback: float) -> float:
	if animation_tree.anim_player != NodePath(""):
		var ap: AnimationPlayer = animation_tree.get_node_or_null(animation_tree.anim_player) as AnimationPlayer
		if ap:
			# 骑乘左右劈用专用动画的长度（时机对齐）；其余仍按地面动画
			if riding and (not loadout or loadout.held == "back") and RIDE_ATTACK_SWAP.has(clip):
				var ride_name: StringName = RIDE_ATTACK_SWAP[clip]
				if ap.has_animation(ride_name):
					return ap.get_animation(ride_name).get_length()
			if loadout and (clip.begins_with("attack_") or clip.begins_with("block_")):
				var actual := loadout.clip_for(clip)
				if ap.has_animation(actual):
					return ap.get_animation(actual).length
			if ap.has_animation(clip):
				return ap.get_animation(clip).get_length()
			# 持剑动画带 s_ 前缀
			var sname: String = "s_" + clip
			if ap.has_animation(sname):
				return ap.get_animation(sname).get_length()
	return fallback

func _find_group_ancestor(node: Node, group_name: StringName) -> Node:
	var n: Node = node
	while n:
		if n.is_in_group(group_name):
			return n
		n = n.get_parent()
	return null

func _on_block_area_entered(area: Area3D) -> void:
	if not is_blocking:
		return
	var enemy: Node = _find_group_ancestor(area, &"enemy")
	if enemy == null:
		return
	if enemy.has_method("is_in_block_window") and not bool(enemy.is_in_block_window()):
		return
	var serial: int = int(enemy.get("_attack_serial"))
	if try_block_incoming(String(enemy.get("_attack_dir")), serial, enemy) == "":
		return
	_apply_block_feedback(area, Vector3.ZERO, 6.0)
	enemy.on_weapon_clash(block_dir)

func _on_weapon_swept(area: Area3D, _hit_point: Vector3, _impact_speed: float, _hit_normal: Vector3) -> void:
	if not is_attacking and not is_blocking:
		return
	var enemy: Node = _find_group_ancestor(area, &"enemy")
	if enemy == null:
		return
	if is_attacking and _strike_live():
		if enemy.has_method("try_block_incoming"):
			var dir: String = String(enemy.try_block_incoming(current_attack, attack_gen))
			if dir != "":
				on_weapon_clash(dir, area, _hit_normal, _impact_speed)
	elif is_blocking and enemy.has_method("is_in_block_window") and bool(enemy.is_in_block_window()):
		var incoming: String = String(enemy.get("_attack_dir"))
		var serial: int = int(enemy.get("_attack_serial"))
		var dir: String = try_block_incoming(incoming, serial, enemy)
		if dir != "":
			_apply_block_feedback(area, _hit_normal, _impact_speed)
			if enemy.has_method("on_weapon_clash"):
				enemy.on_weapon_clash(dir)

# Cache a short inharmonic metal sound. No disk loads during combat.
func _prepare_clang() -> void:
	var pcm := PackedByteArray()
	var rng := RandomNumberGenerator.new()
	rng.seed = 421
	for i in range(14400):
		var t := float(i) / 32000.0
		var noise := rng.randf_range(-1.0, 1.0)
		var strike := (noise * 0.42 + sin(TAU * 264.0 * t) * 0.3) * exp(-90.0 * t)
		var ring := (sin(TAU * 932.0 * t) * 0.23 + sin(TAU * 1587.0 * t) * 0.18) * exp(-14.0 * t)
		ring += (sin(TAU * 3171.0 * t) + sin(TAU * 4590.0 * t)) * 0.13 * exp(-26.0 * t)
		var sample := int(clampf(strike + ring, -1.0, 1.0) * 32000.0)
		pcm.append(sample & 255)
		pcm.append((sample >> 8) & 255)
	_ring = AudioStreamWAV.new()
	_ring.format = AudioStreamWAV.FORMAT_16_BITS
	_ring.mix_rate = 32000
	_ring.data = pcm
	_sound = AudioStreamPlayer.new()
	_sound.stream = _ring
	_sound.max_polyphony = 3
	add_child(_sound)

func _apply_block_feedback(other: Area3D, hit_normal: Vector3, impact_speed: float, defending := true) -> void:
	var strength := clampf(impact_speed / 16.0, 0.35, 1.0)
	var side := block_dir if defending else current_attack
	match side:
		"left": _kick = Vector2(1.0, -0.22)
		"right": _kick = Vector2(-1.0, -0.22)
		"up": _kick = Vector2(0.0, -1.0)
		_: _kick = Vector2(0.0, 0.8)
	if not defending:
		_kick *= -0.65
	_cam_shake_time = 0.18
	_cam_shake_amp = lerpf(0.032, 0.072, strength)
	if block_volume_db > -60.0:
		var level := block_volume_db - 5.0 * (1.0 - strength)
		# 编队兵格挡时由盾牌所在位置发声。独立动作演示保留原来的格挡声。
		if Sounds.has_listener(self):
			if defending or other != null:
				var cue := "shield" if defending and loadout and loadout.shield else "parry"
				Sounds.at(self, cue, level + 9.0)
		elif _sound and AudioServer.get_driver_name() != "Dummy":
			_sound.pitch_scale = (1.02 if defending else 0.88) + strength * 0.08
			_sound.volume_db = level
			_sound.play()
	_spawn_block_spark(other, hit_normal, defending)

# Use the visible mesh endpoints, including each blade's scale and rotation.
func _blade_segment(area: Area3D) -> PackedVector3Array:
	if loadout and area == weapon_area:
		if is_blocking and loadout.shield:
			var off: Node3D = loadout.rig.parts[loadout.current_off]
			return PackedVector3Array([off.to_global(Vector3(-0.20, 0.135, -0.10)), off.to_global(Vector3(0.20, 0.135, -0.10))])
		return PackedVector3Array([area.to_global(Vector3(0,0,0.06)), area.to_global(Vector3(0,0,area.get("visual_reach")))])
	var blade := area.get_node_or_null("Blade") as MeshInstance3D
	if blade == null or blade.mesh == null:
		return PackedVector3Array()
	var bounds := blade.get_aabb()
	var half := Vector3.BACK * bounds.size.z * 0.5
	return PackedVector3Array([blade.to_global(bounds.get_center() - half), blade.to_global(bounds.get_center() + half)])

func _spawn_block_spark(other: Area3D, hit_normal: Vector3, defending: bool) -> void:
	if get_tree().current_scene == null or not is_instance_valid(other):
		return
	var own := _blade_segment(weapon_area)
	var theirs := _blade_segment(other)
	if own.is_empty() or theirs.is_empty():
		return
	var pair := Geometry3D.get_closest_points_between_segments(own[0], own[1], theirs[0], theirs[1])
	var point := (pair[0] + pair[1]) * 0.5
	# Direction-only blocks may occur with a visible gap. Anchor to the guard.
	if pair[0].distance_to(pair[1]) > 0.12:
		point = pair[0] if defending else pair[1]
	var normal: Vector3 = hit_normal
	if normal.length_squared() < 0.0001:
		normal = global_transform.basis.z
	var particles := GPUParticles3D.new()
	particles.amount = 12
	particles.lifetime = 0.22
	particles.one_shot = true
	particles.explosiveness = 1.0
	particles.emitting = false
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.015, 0.015, 0.055)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1.0, 0.82, 0.35)
	material.emission_enabled = true
	material.emission = Color(1.0, 0.65, 0.2)
	material.emission_energy_multiplier = 4.0
	mesh.material = material
	particles.draw_pass_1 = mesh
	var process := ParticleProcessMaterial.new()
	process.direction = normal.normalized()
	process.spread = 70.0
	process.initial_velocity_min = 1.2
	process.initial_velocity_max = 3.8
	process.gravity = Vector3(0, -5.0, 0)
	process.scale_min = 0.5
	process.scale_max = 1.2
	particles.process_material = process
	get_tree().current_scene.add_child(particles)
	particles.global_position = point
	particles.emitting = true
	await get_tree().create_timer(0.6).timeout
	if is_instance_valid(particles):
		particles.queue_free()

func try_block_incoming(attack_dir: String, serial: int, source: Node) -> String:
	if is_hit_stunned() or not is_blocking or not melee.guarding():
		return ""
	if attack_dir == "projectile" or serial == _resolved_swings.get(source.get_instance_id(), -1):
		return ""
	var delta := (source as Node3D).global_position - global_position if source is Node3D else Vector3.ZERO
	if not BlockRules.covers(attack_dir, block_dir, combat_facing(), delta,
			loadout != null and loadout.shield, loadout != null and loadout.unarmed()):
		return ""
	_resolved_swings[source.get_instance_id()] = serial
	var shield_mesh: Node3D = loadout.rig.parts.get(loadout.current_off) if loadout and loadout.shield else null
	_guard_recoil.impact(block_dir, weapon_area, shield_mesh)
	if shield_mesh != null:
		world_practice.emit("盾防")
	return block_dir

func _set_blocking(active: bool) -> void:
	if technique.busy() or (active and loadout and not loadout.permits_guard()):
		return
	if is_hit_stunned() or health <= 0.0 or is_mounting or is_dismounting:
		return
	if _rebound != null:
		return
	if not active:
		_guard_recoil.cancel()
		if not melee.defend(""):
			return
		if lmb_held and (not loadout or loadout.permits_melee()):
			is_blocking = false
			_begin_charge()
			return
		_present_melee()
		return
	var bare := loadout != null and loadout.unarmed()
	if melee.defend("up" if bare else block_dir_keep):
		_guard_recoil.cancel()
		mouse_move_delta = Vector2.ZERO
		last_mouse_relative = Vector2.ZERO
		_present_melee()
	attack_buffered = false


func combat_mounted() -> bool:
	return riding


func combat_aim_height() -> float:
	return 1.28 - 0.37 * technique.crouch


func combat_velocity() -> Vector3:
	if riding and is_instance_valid(mount_horse) and mount_horse is CharacterBody3D:
		return mount_horse.velocity
	return velocity


func combat_facing() -> Vector3:
	var yaw := saved_cam_yaw if is_holding_cam else cam_yaw
	return -Vector3(sin(yaw), 0.0, cos(yaw))


var _fists := Blade.new()


func _check_fist() -> void:
	_fists.punch(self, attack_gen, current_attack, loadout.rig.hand(current_attack == "left"), _base_damage * 0.32)


func on_melee_hit() -> void:
	if enable_world_defeat and loadout and is_in_block_window():
		weapon_practice.emit(melee.style)
		world_practice.emit("武器掌握")


func on_ranged_hit(kind: String) -> void:
	if enable_world_defeat:
		weapon_practice.emit(kind)


func on_block_success(_attack_dir: String, impact_speed: float, hit_normal: Vector3, other: Area3D) -> void:
	if not is_blocking:
		return
	_apply_block_feedback(other, hit_normal, impact_speed)

func _strike_live() -> bool:
	return not is_mounting and not is_dismounting and is_attacking and not is_blocking and _blocked_attack_gen != attack_gen and melee.live()

func is_in_block_window() -> bool:
	return ((loadout != null and loadout.unarmed()) or (weapon_hitbox != null and not weapon_hitbox.disabled)) and _strike_live()

func on_weapon_clash(_block_dir: String = "", other: Area3D = null, normal := Vector3.ZERO, speed := 6.0):
	if _rebound != null or _blocked_attack_gen == attack_gen or not is_in_block_window():
		return
	_apply_block_feedback(other, normal, speed, false)
	weapon_area.damage = 0.0
	weapon_hitbox.set_deferred("disabled", true)
	_blocked_attack_gen = attack_gen
	melee.reset()
	attack_buffered = false
	_rebound = BlockRules.rebound(self, animation_tree, attack_sm, ^"parameters/body_blend/blend_amount", clash_stall_time, _finish_rebound)

func _finish_rebound() -> void:
	animation_tree.set("parameters/rebound/scale", 1.0)
	combat_upper_blend = animation_tree.get("parameters/body_blend/blend_amount")
	_rebound = null
	is_attacking = false
	is_recovering = false
	attack_buffered = false
	can_attack = true
	attack_sm.start(&"idle_weapon")
	if _manual_guard and not world_ui_blocked and health > 0.0:
		_set_blocking(true)

func _cancel_rebound() -> void:
	if _rebound != null:
		_rebound.kill()
		_finish_rebound()

func _build_health_bar() -> void:
	var hud := CanvasLayer.new()
	hud.name = "PlayerHUD"
	hud.layer = 10
	add_child(hud)
	var bar := ProgressBar.new()
	bar.name = "PlayerHealthBar"
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	bar.offset_left = -280.0
	bar.offset_top = -52.0
	bar.offset_right = -20.0
	bar.offset_bottom = -20.0
	bar.show_percentage = true
	bar.max_value = max_health
	bar.value = health
	hud.add_child(bar)
	_health_bar = bar

func _update_health_bar() -> void:
	if _health_bar == null:
		return
	_health_bar.max_value = max_health
	_health_bar.value = clampf(health, 0.0, max_health)

func projectile_shield() -> MeshInstance3D:
	if not loadout or not loadout.shield or loadout.busy() or not is_blocking or not melee.guarding() \
			or is_hit_stunned() or health <= 0.0:
		return null
	return loadout.rig.parts.get(loadout.current_off)


func on_projectile_block(shield_mesh: MeshInstance3D, point: Vector3) -> void:
	_guard_recoil.impact(block_dir, weapon_area, shield_mesh, point)
	_apply_block_feedback(null, Vector3.ZERO, 8.0)
	world_practice.emit("盾防")


func take_damage(amount: float, _attack_dir: String = "", enemy: Node = null, mount_mult := -1.0):
	if health <= 0.0 or amount <= 0.0:
		return
	if enemy and enemy.is_in_group("enemy") and _attack_dir != "projectile":
		var serial := int(enemy.get("_attack_serial"))
		if _resolved_swings.get(enemy.get_instance_id(), -1) == serial:
			return
		if mount_mult < 0.0 and enemy.is_in_block_window() and try_block_incoming(_attack_dir, serial, enemy) != "":
			enemy.on_weapon_clash(block_dir)
			_apply_block_feedback(enemy.weapon_area, Vector3.ZERO, 6.0)
			return
		if amount > 0.0:
			_resolved_swings[enemy.get_instance_id()] = serial
	# Only an unreleased raise survives. Further hits extend the same input window.
	technique.stop(true)
	crouching = false
	_knock = Vector3.ZERO
	if not is_hit_stunned():
		_held_attack_during_stun = is_charging and lmb_held and not _release_pending and not is_attacking
		_interrupted_raise = current_attack if _held_attack_during_stun else ""
	if animation_tree and not animation_tree.active:
		animation_tree.active = true
	_release_pending = false
	_guard_hold_left = -1.0
	_held_guard_during_stun = _held_guard_during_stun or _manual_guard
	_manual_guard = false
	melee.reset()
	_cancel_rebound()
	var was_alive := health > 0.0
	_guard_recoil.cancel()
	if loadout:
		if loadout.busy():
			loadout.cancel(true)
		loadout.rig.fetched.visible = false
	amount *= mount_mult if mount_mult >= 0.0 else _world_defense
	health -= amount
	Sounds.hit(self, enemy, _attack_dir, _world_defense < 0.99 or mount_mult >= 0.0)
	if enable_world_defeat:
		world_hit.emit(amount)
	if was_alive and amount > 0.0:
		HitBlood.burst(self, enemy, amount)
	_update_health_bar()
	# 受击时强制中断举剑/挥剑/格挡，播放受击动画（不再卡在攻击状态）
	attack_gen += 1
	is_charging = false
	is_attacking = false
	is_recovering = false
	is_block_recovering = false
	is_blocking = false
	attack_buffered = false
	attack_started_moving = false
	_lateral_attack_phase = 0
	if weapon_hitbox:
		weapon_hitbox.set_deferred("disabled", true)
	lmb_held = false
	block_dir = ""
	can_attack = false
	_hit_stun = BlockRules.HIT_STUN
	if attack_sm:
		var idle := "s_idle_weapon"
		if loadout:
			idle = loadout.clip_for("idle_weapon") if has_weapon else "idle_empty"
		CharacterMotion.capture(animation_tree.get_node(animation_tree.anim_player), skeleton, &"hit_empty", idle)
		animation_tree.set("parameters/rebound/scale", _get_anim_length("hit_empty", BlockRules.HIT_STUN) / BlockRules.HIT_STUN)
		attack_sm.start(&"hit_empty")
	if health <= 0:
		_die()

func enter_defeat() -> void:
	if enable_world_defeat and not _defeated:
		health = 0.0
		_die()

func _die():
	if _defeated:
		return
	if loadout:
		loadout.cancel(true)
	_update_health_bar()
	melee.reset()
	_manual_guard = false
	_guard_hold_left = -1.0
	is_charging = false
	_release_pending = false
	if animation_tree and not animation_tree.active:
		animation_tree.active = true
	if attack_sm:
		animation_tree.set("parameters/rebound/scale", 1.0)
		attack_sm.start(&"death")
	if not enable_world_defeat:
		set_physics_process(false)
		return
	_defeated = true
	health = 0.0
	if _health_bar:
		_health_bar.visible = false
	if weapon_area:
		# 碰撞形状在物理步结束后才禁用，先阻止同帧排队的接触再次生效。
		weapon_area.damage = 0.0
	_hit_stun = 0.0
	_held_attack_during_stun = false
	_held_guard_during_stun = false
	_interrupted_raise = ""
	current_attack = ""
	mouse_move_delta = Vector2.ZERO
	last_mouse_relative = Vector2.ZERO
	is_holding_cam = false
	cam_returning = false
	cam_lock = false
	is_moving = false
	was_moving = false
	was_in_combat = false
	jump_vel = Vector3.ZERO
	velocity = Vector3.ZERO
	if riding and is_instance_valid(mount_horse):
		# 维持上下马动画和双方绑定，碰撞层仍由下马流程还原。
		mount_horse.halt()
	if mount_prompt:
		mount_prompt.visible = false
	defeated.emit()

func is_defeated() -> bool:
	return _defeated

func recover_from_defeat() -> bool:
	if not _defeated or max_health <= 0.0:
		return false
	_defeated = false
	if _health_bar:
		_health_bar.visible = true
	# 只恢复继续行动需要的最小生命，战败结算由主世界负责。
	health = minf(1.0, max_health)
	can_attack = true
	combat_upper_blend = 0.0
	aim_pitch = 0.0
	_cam_shake_time = 0.0
	animation_tree.set("parameters/body_blend/blend_amount", 0.0)
	if attack_sm:
		attack_sm.start(&"idle_weapon")
	if not riding:
		idle_face_yaw = rotation.y
		last_anim_state = ""
	if cam_default_marker:
		cam_target = _cam_base_marker_pos()
	_update_health_bar()
	return true

func is_dead() -> bool:
	return health <= 0 and not _defeated

# ===== 调试：--turntest 上马后自动左/右各转 5 秒，统计渲染帧 yaw 跳变 =====
# 判据：转向期间（排除上马/落座位移帧）每渲染帧 |dyaw| 应 ≤3°。
# 这条探针就是 2026-12-12 定位「人和马一起抽」用的：修前出现 +7.36 / −5.93 的帧，
# 修后（TURN_KEEP_BONES 去掉脊柱骨）最大 1.43°、>3° 的帧 0 个。
func start_turn_probe() -> void:
	_turntest = true
	var guard := 0
	while (mount_horse == null or is_mounting) and guard < 1800:
		await get_tree().physics_frame
		guard += 1
	for _w in 20:
		await get_tree().physics_frame
	_rv_prev_yaw = global_rotation.y
	_rv_prev_pos = global_position
	_rv_on = true
	print("[turn] ===== 左转 5 秒 =====")
	Input.action_press("move_left")
	await _turn_window(5000)
	Input.action_release("move_left")
	print("[turn] ===== 右转 5 秒 =====")
	for _q in 30:
		await get_tree().physics_frame
	Input.action_press("move_right")
	await _turn_window(5000)
	Input.action_release("move_right")
	_rv_on = false
	get_tree().quit()


func _turn_window(ms: int) -> void:
	_rv_max = 0.0
	_rv_bad = 0
	_rv_n = 0
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms and not is_dismounting:
		await get_tree().physics_frame
	print("[turn] 渲染帧 %d，|dyaw| 最大 %.2f°，>3° 的帧 %d"
			% [_rv_n, _rv_max, _rv_bad])
