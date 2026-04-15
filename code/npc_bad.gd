extends Node3D
# ======== 受击进入战斗状态=======
signal combat_state_changed(in_combat: bool, attacker: Node3D)
@export var combat_memory_time: float = 6.0 # 最后一次受击后，保持战斗状态的时间（秒）
var is_in_combat: bool = false
var combat_target: Node3D = null
@onready var combat_lost_timer: Timer = $CombatLostTimer

# ========= 待机巡逻参数 =========
@export var patrol_enabled: bool = true
@export var patrol_radius: float = 4.0              # 以出生点为圆心的巡逻半径（米）
@export var patrol_speed_ratio: float = 0.55        # 巡逻速度 = move_speed * ratio
@export var patrol_reach_distance: float = 0.35     # 到达巡逻点判定距离
@export var patrol_wait_min_sec: float = 0.8
@export var patrol_wait_max_sec: float = 1.8
# 玩家靠近后停步并持续朝向玩家
@export var face_player_stop_distance: float = 3.0  # 1米

# ========= 敌人互相避让 =========
@export var avoid_radius: float = 1.4              # 与其他敌人的避让半径
@export var avoid_weight: float = 1.2              # 避让权重
@export_range(1, 16, 1) var avoid_max_neighbors: int = 6

# ========= 卡住重选巡逻点 =========
@export var patrol_stuck_repath_sec: float = 0.8   # 卡住多久后换目标
var _patrol_stuck_time: float = 0.0


# ========= 战斗参数 =========
@export var move_speed: float = 3.5
@export var chase_range: float = 16.0
@export var attack_range: float = 2.1
@export var stop_distance: float = 1.5
@export var max_hp: float = 120.0
@export var attack_damage: float = 14.0
@export var attack_cooldown_sec: float = 1.2
@export var attack_hit_start_sec: float = 0.18
@export var attack_hit_end_sec: float = 0.45
@export var death_free_delay_sec: float = 1.1

# 动画名
@export var attack_animation_name: StringName = &"1H_Melee_Attack_Slice_Horizontal"
@export var hit_animation_name: StringName = &"Hit_A"
@export var death_animation_name: StringName = &"Death_A"
@export var move_idle_animation_name: StringName = &"Idle"
@export var move_walk_animation_name: StringName = &"Walking_A"

# 节点路径
@export var animation_tree_path: NodePath = NodePath("CharacterBody3D/enemy/AnimationTree")
@export var animation_player_path: NodePath = NodePath("CharacterBody3D/enemy/AnimationPlayer")
@export var head_hp_bar_path: NodePath = NodePath("HeadHealthBar3D/HealthViewport/EnemyHPBar3D")
@export var head_hp_root_path: NodePath = NodePath("HeadHealthBar3D")
@export var head_hp_world_offset: Vector3 = Vector3(0.0, 2.5, 0.0)
@export var weapon_tip_path: NodePath = NodePath(
	"CharacterBody3D/enemy/Rig/Skeleton3D/handslot_r/Knife/TipMarker"
)
@export var weapon_hitbox_radius: float = 0.28

const HURTBOX_GROUP: StringName = &"hurtbox"
const PLAYER_HURTBOX_LAYER: int = 5
const ENEMY_HURTBOX_LAYER: int = 6

@export var coin_pickup_scene: PackedScene
@export_range(1, 99, 1) var coin_drop_count: int = 1
@export var coin_scatter_radius: float = 0.6
@export var coin_spawn_height: float = 0.35


@onready var body: CharacterBody3D = $CharacterBody3D
@onready var model: Node3D = $CharacterBody3D/enemy
@onready var anim_tree: AnimationTree = get_node_or_null(animation_tree_path)
@onready var anim_player: AnimationPlayer = get_node_or_null(animation_player_path)
@onready var head_hp_bar: ProgressBar = get_node_or_null(head_hp_bar_path)
@onready var head_hp_root: Node3D = get_node_or_null(head_hp_root_path)

@onready var bar_sprite: Sprite3D = $HeadHealthBar3D/BarSprite
@onready var hp_viewport: SubViewport = $HeadHealthBar3D/HealthViewport

var _patrol_center: Vector3 = Vector3.ZERO
var _patrol_target: Vector3 = Vector3.ZERO
var _has_patrol_target: bool = false
var _patrol_wait_left: float = 0.0

var _player: Node3D
var _hp: float = 0.0
var _is_dead: bool = false
var _is_hurt: bool = false
var _is_attacking: bool = false
var _is_in_combat_mode: bool = false

var _hurtbox: Area3D
var _weapon_hitbox: Area3D
var _hit_targets: Dictionary = {}

var _attack_cooldown_timer: Timer
var _attack_hit_open_timer: Timer
var _attack_hit_close_timer: Timer
var _hurt_recover_timer: Timer
var _death_free_timer: Timer

var _animtree_property_names: Dictionary = {}

func _ready() -> void:
	if coin_pickup_scene == null:
		coin_pickup_scene = load("res://scene/collectible.tscn") as PackedScene

	if bar_sprite == null or hp_viewport == null:
		push_error("HeadHealthBar3D/BarSprite or HealthViewport is missing")
	else:
		bar_sprite.texture = hp_viewport.get_texture()

	_hp = max_hp
	_sync_hp_ui()
	
	add_to_group("enemy")
	_hp = max_hp
	_player = _find_player()

	if anim_tree:
		anim_tree.active = true
		for p in anim_tree.get_property_list():
			_animtree_property_names[String(p.get("name", ""))] = true
	if anim_player:
		anim_player.animation_finished.connect(_on_animation_finished)

	_setup_timers()
	_setup_hurtbox()
	_setup_weapon_hitbox()
	_sync_hp_ui()
	# 兼容编辑器未正确设置 Timer 的情况，运行时兜底配置
	combat_lost_timer.one_shot = true
	combat_lost_timer.wait_time = combat_memory_time
	combat_lost_timer.timeout.connect(_on_combat_lost_timer_timeout)
	
	_patrol_center = body.global_position


func _physics_process(delta: float) -> void:
	_update_head_hp_anchor()

	if _is_dead:
		return

	if _player == null or not is_instance_valid(_player):
		_player = _find_player()
		if _player == null:
			return

	if not body.is_on_floor():
		body.velocity += body.get_gravity() * delta

	var to_player: Vector3 = _player.global_position - body.global_position
	var horizontal: Vector3 = Vector3(to_player.x, 0.0, to_player.z)
	var dist: float = horizontal.length()

	# 玩家进入1米：停止移动并持续朝向玩家（仅在未攻击、未受击时生效）
	if (
		not _is_in_combat_mode
		and dist <= face_player_stop_distance
		and not _is_attacking
		and not _is_hurt
	):
		_stop_and_face_player(horizontal, delta)
		return

# 未进入战斗模式时：执行随机巡逻
	if not _is_in_combat_mode:
		_update_patrol(delta)
		return
	
	# 只要还在追击范围内，就持续刷新战斗记忆，避免“打空几次就脱战”
	if dist <= chase_range:
		_refresh_combat_memory()
	
	if dist > chase_range:
		_idle_move(delta)
		return

	_face_target(horizontal, delta)

	if _is_hurt or _is_attacking:
		body.velocity.x = move_toward(body.velocity.x, 0.0, move_speed * 2.0)
		body.velocity.z = move_toward(body.velocity.z, 0.0, move_speed * 2.0)
		body.move_and_slide()
		return

	if dist <= attack_range and _attack_cooldown_timer.is_stopped():
		_start_attack()
		return

	if dist > stop_distance:
		var dir := horizontal.normalized()
		body.velocity.x = dir.x * move_speed
		body.velocity.z = dir.z * move_speed
		_set_move_blend(1.0)
	else:
		body.velocity.x = move_toward(body.velocity.x, 0.0, move_speed * 3.0)
		body.velocity.z = move_toward(body.velocity.z, 0.0, move_speed * 3.0)
		_set_move_blend(0.0)

	body.move_and_slide()

func _update_head_hp_anchor() -> void:
	if head_hp_root == null:
		return
	head_hp_root.global_position = body.global_position + head_hp_world_offset

func receive_damage(amount: float, _from: Node = null) -> void:
	if _is_dead:
		return
	_hp = maxf(0.0, _hp - amount)
	_sync_hp_ui()
	if _from is Node3D:
		notify_hit_by_player(_from as Node3D, int(amount))
	if _hp <= 0.0:
		_die()
	else:
		_play_hit_reaction()

func _play_hit_reaction() -> void:
	_is_hurt = true
	_is_attacking = false
	_close_weapon_hitbox()
	_set_animtree_condition("Attack", false)
	_set_animtree_condition("Hit", true)

	if anim_tree:
		anim_tree.active = false
	if anim_player and anim_player.has_animation(String(hit_animation_name)):
		anim_player.play(String(hit_animation_name))

	_hurt_recover_timer.start(0.32)

func _recover_from_hit() -> void:
	if _is_dead:
		return
	_is_hurt = false
	_set_animtree_condition("Hit", false)
	if anim_tree:
		anim_tree.active = true
	else:
		_set_move_blend(0.0)

func _die() -> void:
	_is_dead = true
	_is_hurt = false
	_is_attacking = false
	_close_weapon_hitbox()
	_set_animtree_condition("Attack", false)
	_set_animtree_condition("Hit", false)
	_set_animtree_condition("Dead", true)
	_is_in_combat_mode = false

	if body.has_node("CollisionShape3D"):
		var c: CollisionShape3D = body.get_node("CollisionShape3D")
		c.disabled = true
	if _hurtbox:
		# 在碰撞信号回调链中延迟关闭，避免 "Function blocked during in/out signal"。
		_hurtbox.set_deferred("monitorable", false)
		_hurtbox.set_deferred("monitoring", false)

	if anim_tree:
		anim_tree.active = false
	if anim_player and anim_player.has_animation(String(death_animation_name)):
		anim_player.play(String(death_animation_name))

	_drop_coins()

	_sync_hp_ui()
	_death_free_timer.start(death_free_delay_sec)

func _start_attack() -> void:
	if anim_player == null:
		return
	
	_refresh_combat_memory()
	_is_attacking = true
	_hit_targets.clear()
	_attack_cooldown_timer.start(attack_cooldown_sec)
	_set_animtree_condition("Attack", true)

	if anim_tree:
		anim_tree.active = false

	if anim_player.has_animation(String(attack_animation_name)):
		anim_player.play(String(attack_animation_name))
	else:
		_is_attacking = false
		_set_animtree_condition("Attack", false)
		if anim_tree:
			anim_tree.active = true
		return

	_attack_hit_open_timer.wait_time = attack_hit_start_sec
	_attack_hit_close_timer.wait_time = attack_hit_end_sec
	_attack_hit_open_timer.start()
	_attack_hit_close_timer.start()

func _on_animation_finished(anim_name: StringName) -> void:
	if anim_name == attack_animation_name:
		_is_attacking = false
		_set_animtree_condition("Attack", false)
		_close_weapon_hitbox()
		if anim_tree and not _is_hurt and not _is_dead:
			anim_tree.active = true
		elif not _is_hurt and not _is_dead:
			_set_move_blend(0.0)
	elif anim_name == hit_animation_name:
		_recover_from_hit()

func _on_weapon_hitbox_area_entered(area: Area3D) -> void:
	if _is_dead:
		return
	if not area.is_in_group(HURTBOX_GROUP):
		return
	var target: Node = area.get_meta("owner", null)
	if target == null or target == self:
		return
	var id := target.get_instance_id()
	if _hit_targets.has(id):
		return
	_hit_targets[id] = true
	if target.has_method("receive_damage"):
		target.receive_damage(attack_damage, self)
		_refresh_combat_memory()

func _open_weapon_hitbox() -> void:
	if _weapon_hitbox:
		_weapon_hitbox.monitoring = true

func _close_weapon_hitbox() -> void:
	if _weapon_hitbox:
		_weapon_hitbox.monitoring = false
	_attack_hit_open_timer.stop()
	_attack_hit_close_timer.stop()
	_hit_targets.clear()

func _setup_hurtbox() -> void:
	_hurtbox = Area3D.new()
	_hurtbox.name = "Hurtbox"
	body.add_child(_hurtbox)

	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.55
	cap.height = 1.6
	cs.shape = cap
	cs.position = Vector3(0.0, 1.0, 0.0)
	_hurtbox.add_child(cs)

	_hurtbox.add_to_group(HURTBOX_GROUP)
	_hurtbox.set_meta("owner", self)
	_hurtbox.collision_layer = 1 << (ENEMY_HURTBOX_LAYER - 1)
	_hurtbox.collision_mask = 0
	_hurtbox.monitorable = true
	_hurtbox.monitoring = false

func _setup_weapon_hitbox() -> void:
	var tip: Node3D = get_node_or_null(weapon_tip_path)
	if tip == null:
		push_warning("enemy weapon tip missing: %s" % String(weapon_tip_path))
		return

	_weapon_hitbox = Area3D.new()
	_weapon_hitbox.name = "WeaponHitbox"
	tip.add_child(_weapon_hitbox)

	var cs := CollisionShape3D.new()
	var s := SphereShape3D.new()
	s.radius = weapon_hitbox_radius
	cs.shape = s
	_weapon_hitbox.add_child(cs)

	_weapon_hitbox.collision_layer = 0
	_weapon_hitbox.collision_mask = 1 << (PLAYER_HURTBOX_LAYER - 1)
	_weapon_hitbox.monitorable = false
	_weapon_hitbox.monitoring = false
	_weapon_hitbox.area_entered.connect(_on_weapon_hitbox_area_entered)

func _setup_timers() -> void:
	_attack_cooldown_timer = Timer.new()
	_attack_cooldown_timer.one_shot = true
	add_child(_attack_cooldown_timer)

	_attack_hit_open_timer = Timer.new()
	_attack_hit_open_timer.one_shot = true
	_attack_hit_open_timer.timeout.connect(_open_weapon_hitbox)
	add_child(_attack_hit_open_timer)

	_attack_hit_close_timer = Timer.new()
	_attack_hit_close_timer.one_shot = true
	_attack_hit_close_timer.timeout.connect(_close_weapon_hitbox)
	add_child(_attack_hit_close_timer)

	_hurt_recover_timer = Timer.new()
	_hurt_recover_timer.one_shot = true
	_hurt_recover_timer.timeout.connect(_recover_from_hit)
	add_child(_hurt_recover_timer)

	_death_free_timer = Timer.new()
	_death_free_timer.one_shot = true
	_death_free_timer.timeout.connect(queue_free)
	add_child(_death_free_timer)

func _find_player() -> Node3D:
	var players := get_tree().get_nodes_in_group("player")
	if players.size() > 0:
		return players[0] as Node3D
	return get_tree().get_root().get_node_or_null("Main/Player")

func _idle_move(delta: float) -> void:
	body.velocity.x = move_toward(body.velocity.x, 0.0, move_speed * 2.0 * delta * 60.0)
	body.velocity.z = move_toward(body.velocity.z, 0.0, move_speed * 2.0 * delta * 60.0)
	_set_move_blend(0.0)
	body.move_and_slide()

func _face_target(dir: Vector3, delta: float) -> void:
	if dir.length_squared() < 0.0001:
		return
	var yaw := atan2(dir.x, dir.z)
	model.global_rotation.y = lerp_angle(model.global_rotation.y, yaw, delta * 10.0)

func _set_move_blend(v: float) -> void:
	if anim_tree:
		anim_tree.set("parameters/Move/blend_position", v)
		return

	# Fallback: 没有 AnimationTree 时，直接驱动 AnimationPlayer 的待机/行走动画。
	if anim_player == null or _is_dead or _is_hurt or _is_attacking:
		return

	var target_anim: StringName = move_walk_animation_name if v > 0.1 else move_idle_animation_name
	var target_anim_str: String = String(target_anim)
	if not anim_player.has_animation(target_anim_str):
		return
	if anim_player.current_animation != target_anim_str:
		anim_player.play(target_anim_str)

func _sync_hp_ui() -> void:
	if head_hp_bar:
		head_hp_bar.max_value = max_hp
		head_hp_bar.value = _hp
		head_hp_bar.visible = not _is_dead

func _set_animtree_condition(condition_name: String, value: bool) -> void:
	if anim_tree == null:
		return
	var key := "parameters/conditions/%s" % condition_name
	if _animtree_property_names.has(key):
		anim_tree.set(key, value)

func _drop_coins() -> void:
	if coin_pickup_scene == null:
		return

	for i in range(coin_drop_count):
		var coin := coin_pickup_scene.instantiate() as Node3D
		get_tree().current_scene.add_child(coin)

		var offset := Vector3(
			randf_range(-coin_scatter_radius, coin_scatter_radius),
			coin_spawn_height,
			randf_range(-coin_scatter_radius, coin_scatter_radius)
		)
		coin.global_position = body.global_position + offset


func notify_hit_by_player(attacker: Node3D, _damage: int = 0) -> void:
	# _damage 参数先保留，后续可用于仇恨权重/日志
	if is_instance_valid(attacker):
		combat_target = attacker

	if not is_in_combat:
		is_in_combat = true
		combat_state_changed.emit(true, combat_target)

	# 关键：驱动你现有追击逻辑使用的变量
	_is_in_combat_mode = true

	# 每次受击刷新战斗记忆
	combat_lost_timer.start(combat_memory_time)

func _on_combat_lost_timer_timeout() -> void:
	is_in_combat = false
	_is_in_combat_mode = false
	combat_target = null
	combat_state_changed.emit(false, null)
	
func _refresh_combat_memory() -> void:
	if not _is_in_combat_mode:
		return
	combat_lost_timer.start(combat_memory_time)

func _pick_next_patrol_target() -> void:
	# 在圆形范围内均匀随机一点（sqrt 让分布更均匀）
	var angle := randf() * TAU
	var radius := sqrt(randf()) * patrol_radius
	var offset := Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
	_patrol_target = _patrol_center + offset
	_has_patrol_target = true
	_patrol_stuck_time = 0.0

func _update_patrol(delta: float) -> void:
	if not patrol_enabled:
		_idle_move(delta)
		return

	if not body.is_on_floor():
		body.velocity += body.get_gravity() * delta

	if _patrol_wait_left > 0.0:
		_patrol_wait_left = maxf(0.0, _patrol_wait_left - delta)
		_idle_move(delta)
		return

	if not _has_patrol_target:
		_pick_next_patrol_target()

	var to_target := _patrol_target - body.global_position
	to_target.y = 0.0
	var dist := to_target.length()

	if dist <= patrol_reach_distance:
		_has_patrol_target = false
		_patrol_wait_left = randf_range(patrol_wait_min_sec, patrol_wait_max_sec)
		_idle_move(delta)
		return

	var dir := to_target / maxf(dist, 0.001)
	var separation := _compute_enemy_separation()
	var move_dir := dir + separation * avoid_weight

	if move_dir.length_squared() > 0.0001:
		move_dir = move_dir.normalized()
	else:
		move_dir = dir

	body.velocity.x = move_dir.x * move_speed * patrol_speed_ratio
	body.velocity.z = move_dir.z * move_speed * patrol_speed_ratio
	_face_target(move_dir, delta)
	_set_move_blend(0.45)
	body.move_and_slide()

# 被同类顶住时，自动重选巡逻点，避免长时间抱团
	var horizontal_speed := Vector2(body.velocity.x, body.velocity.z).length()
	if dist > patrol_reach_distance * 1.8 and horizontal_speed < 0.08:
		_patrol_stuck_time += delta
		if _patrol_stuck_time >= patrol_stuck_repath_sec:
			_has_patrol_target = false
			_patrol_wait_left = randf_range(0.1, 0.4)
			_patrol_stuck_time = 0.0
	else:
		_patrol_stuck_time = 0.0

func _stop_and_face_player(horizontal_to_player: Vector3, delta: float) -> void:
	_face_target(horizontal_to_player, delta)
	body.velocity.x = move_toward(body.velocity.x, 0.0, move_speed * 3.0)
	body.velocity.z = move_toward(body.velocity.z, 0.0, move_speed * 3.0)
	_set_move_blend(0.0)
	body.move_and_slide()

func _compute_enemy_separation() -> Vector3:
	
	var steer := Vector3.ZERO
	var count := 0
	var radius_sq := avoid_radius * avoid_radius

	for n in get_tree().get_nodes_in_group("enemy"):
		if n == self:
			continue
		if not (n is Node3D):
			continue

		var other := n as Node3D
		if not is_instance_valid(other):
			continue

		var offset := body.global_position - other.global_position
		offset.y = 0.0
		var d2 := offset.length_squared()
		if d2 <= 0.0001 or d2 > radius_sq:
			continue

		var d := sqrt(d2)
		# 距离越近，推开越强
		steer += (offset / d) * (1.0 - d / avoid_radius)
		count += 1
		if count >= avoid_max_neighbors:
			break

	if count == 0:
		return Vector3.ZERO

	return steer / float(count)

func set_patrol_center(world_pos: Vector3) -> void:
	_patrol_center = world_pos
	_has_patrol_target = false
	_patrol_wait_left = 0.0
	_patrol_stuck_time = 0.0
