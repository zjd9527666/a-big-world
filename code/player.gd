extends CharacterBody3D

@export var WALK_SPEED: float = 3.5
@export var RUN_SPEED: float = 6.5
@export var JUMP_VELOCITY: float = 4.5
@export var camera: Camera3D
@export var model: Node3D
@export var target_angle: float = PI
@export var combo_window_sec: float = 0.35
@export var heavy_interrupt_combo: bool = true
@export var _controls_enabled: bool = true

@export var animation_tree_path: NodePath = NodePath("Player/AnimationTree")
@export var animation_player_path: NodePath = NodePath("Player/AnimationPlayer")
@onready var anim_tree: AnimationTree = get_node(animation_tree_path)
@onready var anim_player: AnimationPlayer = get_node(animation_player_path)

# 攻击动画
const ATTACK_1: StringName = &"1H_Melee_Attack_Slice_Horizontal"
const ATTACK_2: StringName = &"1H_Melee_Attack_Slice_Diagonal"
const ATTACK_3: StringName = &"1H_Melee_Attack_Chop"
const ATTACK_4: StringName = &"1H_Melee_Attack_Stab"
const HEAVY_ATTACK: StringName = &"2H_Melee_Attack_Stab"
const JUMP_ANIM: StringName = &"Jump_Idle"
const ATTACK_CHAIN: Array[StringName] = [ATTACK_1, ATTACK_2, ATTACK_3, ATTACK_4]

# 受击/死亡动画（按你模型实际名字改）
@export var hit_animation_name: StringName = &"Hit_A"
@export var death_animation_name: StringName = &"Death_A"

# 战斗参数
@export var light_attack_damage: float = 18.0
@export var heavy_attack_damage: float = 36.0
@export var light_hit_start_sec: float = 0.12
@export var light_hit_end_sec: float = 0.38
@export var heavy_hit_start_sec: float = 0.20
@export var heavy_hit_end_sec: float = 0.55
@export var death_reset_delay_sec: float = 1.2

# 生命/气力
@export var max_hp: float = 100.0
@export var hp_regen_per_sec: float = 0.0
@export var max_stamina: float = 100.0
@export var run_stamina_cost_per_sec: float = 10.0
@export var heavy_attack_stamina_cost: float = 35.0
@export var stamina_regen_per_sec: float = 18.0
@export_range(0.0, 1.0, 0.01) var run_enter_threshold_ratio: float = 0.35
@export_range(0.0, 1.0, 0.01) var run_exit_threshold_ratio: float = 0.20

# UI 路径
@export var hp_bar_path: NodePath = NodePath("../UI/player_status/StatusPanel/HPContainer/HPBar")
@export var stamina_bar_path: NodePath = NodePath("../UI/player_status/StatusPanel/StaminaContainer/StaminaBar")
@onready var hp_bar: ProgressBar = get_node_or_null(hp_bar_path)
@onready var stamina_bar: ProgressBar = get_node_or_null(stamina_bar_path)

# 剑尖命中区域
@export var weapon_tip_path: NodePath = NodePath("Player/Rig/Skeleton3D/handslot_r/Knife/TipMarker")
@export var weapon_hitbox_radius: float = 0.28

const HURTBOX_GROUP: StringName = &"hurtbox"
const PLAYER_HURTBOX_LAYER: int = 5
const ENEMY_HURTBOX_LAYER: int = 6

var _speed_param: float = 0.0
var _combo_index: int = 0
var _can_combo: bool = false
var _is_attack_playing: bool = false
var _is_jump_anim_playing: bool = false
var _is_hurt: bool = false
var _is_dead: bool = false

var _combo_timer: Timer
var _attack_window_open_timer: Timer
var _attack_window_close_timer: Timer
var _death_reset_timer: Timer

var _hp: float
var _stamina: float
var _run_latched: bool = false

var _hurtbox: Area3D
var _weapon_hitbox: Area3D
var _attack_profile: Dictionary = {}
var _hit_targets: Dictionary = {}
var _animtree_property_names: Dictionary = {}

var _game_state: Node = null
var _bonus_attack: float = 0.0
var _bonus_defense: float = 0.0
var _bonus_max_stamina: float = 0.0

@warning_ignore("unused_private_class_variable")
var _bonus_max_hp: float = 0.0

func _ready() -> void:
	add_to_group("player")
	anim_tree.active = true
	anim_player.animation_finished.connect(_on_animation_finished)
	for p in anim_tree.get_property_list():
		_animtree_property_names[String(p.get("name", ""))] = true

	_combo_timer = Timer.new()
	_combo_timer.one_shot = true
	_combo_timer.timeout.connect(_on_combo_window_timeout)
	add_child(_combo_timer)

	_attack_window_open_timer = Timer.new()
	_attack_window_open_timer.one_shot = true
	_attack_window_open_timer.timeout.connect(_open_weapon_hitbox)
	add_child(_attack_window_open_timer)

	_attack_window_close_timer = Timer.new()
	_attack_window_close_timer.one_shot = true
	_attack_window_close_timer.timeout.connect(_close_weapon_hitbox)
	add_child(_attack_window_close_timer)

	_death_reset_timer = Timer.new()
	_death_reset_timer.one_shot = true
	_death_reset_timer.timeout.connect(_reset_game_after_death)
	add_child(_death_reset_timer)

	_hp = max_hp
	_stamina = max_stamina
	_setup_hurtbox()
	_setup_weapon_hitbox()
	_sync_status_ui()
	
	_game_state = get_node_or_null("/root/GameState")
	if _game_state and _game_state.has_signal("equipment_changed"):
		_game_state.connect("equipment_changed", _on_equipment_changed)
	_rebuild_equipment_bonus()
	
	if _game_state and _game_state.has_signal("forge_changed"):
		_game_state.connect("forge_changed", _on_forge_changed)

func _on_forge_changed(_item_id: String, _level: int) -> void:
	_rebuild_equipment_bonus()

func _process(delta: float) -> void:
	if not _controls_enabled or _is_dead:
		return
	_update_facing(delta)
	_update_anim_params(delta)

func _physics_process(delta: float) -> void:
	if _is_dead:
		velocity = Vector3.ZERO
		return

	if not _controls_enabled:
		velocity.x = move_toward(velocity.x, 0.0, RUN_SPEED * 2.0)
		velocity.z = move_toward(velocity.z, 0.0, RUN_SPEED * 2.0)
		move_and_slide()
		return

	if not is_on_floor():
		velocity += get_gravity() * delta

	if Input.is_action_just_pressed("ui_accept") and is_on_floor():
		velocity.y = JUMP_VELOCITY

	var input_dir: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var has_move_input: bool = input_dir != Vector2.ZERO
	var wants_run: bool = Input.is_action_pressed("run")
	var stamina_cap: float = max_stamina + _bonus_max_stamina
	var enter_threshold: float = stamina_cap * run_enter_threshold_ratio
	var exit_threshold: float = stamina_cap * run_exit_threshold_ratio

	if _run_latched:
		if _stamina <= exit_threshold or not wants_run or not has_move_input:
			_run_latched = false
	else:
		if _stamina >= enter_threshold and wants_run and has_move_input:
			_run_latched = true

	var is_running: bool = _run_latched
	var attack_speed_scale: float = 0.3 if _is_attack_playing else 1.0
	var move_speed: float = (RUN_SPEED if is_running else WALK_SPEED) * attack_speed_scale

	var direction: Vector3 = (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	direction = direction.rotated(Vector3.UP, camera.global_rotation.y)

	if direction != Vector3.ZERO:
		velocity.x = direction.x * move_speed
		velocity.z = direction.z * move_speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, move_speed)
		velocity.z = move_toward(velocity.z, 0.0, move_speed)

	if is_running:
		_consume_stamina(run_stamina_cost_per_sec * delta)
	if not is_running and not _is_attack_playing:
		_restore_stamina(stamina_regen_per_sec * delta)
	if hp_regen_per_sec > 0.0:
		_heal(hp_regen_per_sec * delta)

	_sync_status_ui()
	move_and_slide()
	_update_jump_animation_state()

func _input(event: InputEvent) -> void:
	if not _controls_enabled or _is_dead or _is_hurt:
		return
	if event.is_action_pressed("attack"):
		_attempt_attack()
	elif event.is_action_pressed("heavy_attack"):
		_attempt_heavy_attack()

func _update_facing(delta: float) -> void:
	var input_dir: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var camera_angle: float = camera.global_rotation.y
	var input_angle: float = atan2(input_dir.x, input_dir.y)
	if input_dir != Vector2.ZERO:
		target_angle = camera_angle + input_angle
	model.global_rotation.y = lerp_angle(model.global_rotation.y, target_angle, delta * 15.0)

func _update_anim_params(delta: float) -> void:
	var horizontal_speed: float = Vector2(velocity.x, velocity.z).length()
	var run_pressed: bool = Input.is_action_pressed("run")
	var max_speed: float = RUN_SPEED if run_pressed else WALK_SPEED
	var target: float = 0.0

	if horizontal_speed > 0.05:
		var t: float = clampf(horizontal_speed / maxf(max_speed, 0.001), 0.0, 1.0)
		target = lerpf(0.5, 1.0, t) if run_pressed else lerpf(0.0, 0.5, t)

	_speed_param = move_toward(_speed_param, target, delta * 6.0)
	anim_tree.set("parameters/Move/blend_position", _speed_param)
	_set_animtree_condition("Run", run_pressed)

func _attempt_attack() -> void:
	if _combo_index == 0 and not _is_attack_playing:
		_play_attack_anim(ATTACK_CHAIN[0])
		_combo_index = 1
		return
	if _can_combo and _combo_index < ATTACK_CHAIN.size():
		_play_attack_anim(ATTACK_CHAIN[_combo_index])
		_combo_index += 1

func _attempt_heavy_attack() -> void:
	if _stamina < heavy_attack_stamina_cost:
		return
	if _is_attack_playing and not heavy_interrupt_combo:
		return
	_consume_stamina(heavy_attack_stamina_cost)
	_play_attack_anim(HEAVY_ATTACK)
	_reset_combo()
	_sync_status_ui()

func _play_attack_anim(anim_name: StringName) -> void:
	if not anim_player.has_animation(String(anim_name)):
		return
	_combo_timer.stop()
	_can_combo = false
	_is_attack_playing = true
	_is_jump_anim_playing = false
	_set_animtree_condition("Attack", true)
	anim_tree.active = false
	anim_player.play(String(anim_name))
	_start_attack_window(anim_name)

func _on_animation_finished(anim_name: StringName) -> void:
	if anim_name == death_animation_name:
		return

	if anim_name == hit_animation_name:
		_is_hurt = false
		_set_animtree_condition("Hit", false)
		anim_tree.active = not _is_jump_anim_playing
		return

	if anim_name == HEAVY_ATTACK:
		_is_attack_playing = false
		_set_animtree_condition("Attack", false)
		_close_weapon_hitbox()
		anim_tree.active = not _is_jump_anim_playing
		return

	if anim_name in ATTACK_CHAIN:
		_is_attack_playing = false
		_set_animtree_condition("Attack", false)
		_close_weapon_hitbox()
		anim_tree.active = not _is_jump_anim_playing

		if anim_name == ATTACK_4:
			_reset_combo()
		else:
			_can_combo = true
			_combo_timer.start(combo_window_sec)

func _on_combo_window_timeout() -> void:
	_reset_combo()

func _reset_combo() -> void:
	_combo_index = 0
	_can_combo = false
	_combo_timer.stop()

func _update_jump_animation_state() -> void:
	if _is_attack_playing or _is_hurt or _is_dead:
		return
	var airborne: bool = not is_on_floor()
	if airborne and not _is_jump_anim_playing:
		if anim_player.has_animation(String(JUMP_ANIM)):
			_is_jump_anim_playing = true
			anim_tree.active = false
			anim_player.play(String(JUMP_ANIM))
		return
	if not airborne and _is_jump_anim_playing:
		_is_jump_anim_playing = false
		anim_tree.active = true

func receive_damage(amount: float, _from: Node = null) -> void:
	if _is_dead:
		return

	var final_damage: float = maxf(1.0, amount - _bonus_defense)
	_hp = maxf(0.0, _hp - final_damage)
	_sync_status_ui()

	if _hp <= 0.0:
		_die()
		return

	_is_hurt = true
	_is_attack_playing = false
	_reset_combo()
	_close_weapon_hitbox()
	_set_animtree_condition("Attack", false)
	_set_animtree_condition("Hit", true)
	anim_tree.active = false

	if anim_player.has_animation(String(hit_animation_name)):
		anim_player.play(String(hit_animation_name))
	else:
		_is_hurt = false
		_set_animtree_condition("Hit", false)
		anim_tree.active = true

func _die() -> void:
	_is_dead = true
	_controls_enabled = false
	_is_hurt = false
	_is_attack_playing = false
	_close_weapon_hitbox()
	_set_animtree_condition("Attack", false)
	_set_animtree_condition("Hit", false)
	_set_animtree_condition("Dead", true)

	if has_node("CollisionShape3D"):
		var c: CollisionShape3D = $CollisionShape3D
		c.disabled = true
	if _hurtbox:
		_hurtbox.monitorable = false
		_hurtbox.monitoring = false

	anim_tree.active = false
	if anim_player.has_animation(String(death_animation_name)):
		anim_player.play(String(death_animation_name))

	_death_reset_timer.start(death_reset_delay_sec)

func _reset_game_after_death() -> void:
	get_tree().reload_current_scene()

func _make_attack_profile(anim_name: StringName) -> Dictionary:
	if anim_name == HEAVY_ATTACK:
		return {
			"damage": heavy_attack_damage + _bonus_attack,
			"start": heavy_hit_start_sec,
			"end": heavy_hit_end_sec
		}
	if anim_name in ATTACK_CHAIN:
		return {
			"damage": light_attack_damage + _bonus_attack,
			"start": light_hit_start_sec,
			"end": light_hit_end_sec
		}
	return {}

func _start_attack_window(anim_name: StringName) -> void:
	_attack_profile = _make_attack_profile(anim_name)
	if _attack_profile.is_empty():
		return
	_hit_targets.clear()
	_attack_window_open_timer.stop()
	_attack_window_close_timer.stop()
	_attack_window_open_timer.wait_time = float(_attack_profile["start"])
	_attack_window_close_timer.wait_time = float(_attack_profile["end"])
	_attack_window_open_timer.start()
	_attack_window_close_timer.start()

func _open_weapon_hitbox() -> void:
	if _weapon_hitbox and not _attack_profile.is_empty():
		_weapon_hitbox.monitoring = true

func _close_weapon_hitbox() -> void:
	if _weapon_hitbox:
		_weapon_hitbox.monitoring = false
	_attack_window_open_timer.stop()
	_attack_window_close_timer.stop()
	_hit_targets.clear()
	_attack_profile.clear()

func _on_weapon_hitbox_area_entered(area: Area3D) -> void:
	if _attack_profile.is_empty():
		return
	if not area.is_in_group(HURTBOX_GROUP):
		return
	var target: Node = area.get_meta("owner", null)
	if target == null or target == self:
		return
	var id: int = target.get_instance_id()
	if _hit_targets.has(id):
		return
	_hit_targets[id] = true

	if target.has_method("receive_damage"):
		target.receive_damage(float(_attack_profile["damage"]), self)

func _setup_hurtbox() -> void:
	_hurtbox = Area3D.new()
	_hurtbox.name = "Hurtbox"
	add_child(_hurtbox)

	var cs: CollisionShape3D = CollisionShape3D.new()
	var shape: CapsuleShape3D = CapsuleShape3D.new()
	shape.radius = 0.55
	shape.height = 1.6
	cs.shape = shape
	cs.position = Vector3(0.0, 1.0, 0.0)
	_hurtbox.add_child(cs)

	_hurtbox.add_to_group(HURTBOX_GROUP)
	_hurtbox.set_meta("owner", self)
	_hurtbox.collision_layer = 1 << (PLAYER_HURTBOX_LAYER - 1)
	_hurtbox.collision_mask = 0
	_hurtbox.monitorable = true
	_hurtbox.monitoring = false

func _setup_weapon_hitbox() -> void:
	var tip: Node3D = get_node_or_null(weapon_tip_path)
	if tip == null:
		push_warning("weapon tip not found: %s" % String(weapon_tip_path))
		return

	_weapon_hitbox = Area3D.new()
	_weapon_hitbox.name = "WeaponHitbox"
	tip.add_child(_weapon_hitbox)

	var cs: CollisionShape3D = CollisionShape3D.new()
	var s: SphereShape3D = SphereShape3D.new()
	s.radius = weapon_hitbox_radius
	cs.shape = s
	_weapon_hitbox.add_child(cs)

	_weapon_hitbox.collision_layer = 0
	_weapon_hitbox.collision_mask = 1 << (ENEMY_HURTBOX_LAYER - 1)
	_weapon_hitbox.monitorable = false
	_weapon_hitbox.monitoring = false
	_weapon_hitbox.area_entered.connect(_on_weapon_hitbox_area_entered)

func _consume_stamina(amount: float) -> void:
	_stamina = maxf(0.0, _stamina - amount)

func _restore_stamina(amount: float) -> void:
	var stamina_cap: float = max_stamina + _bonus_max_stamina
	_stamina = minf(stamina_cap, _stamina + amount)

func _heal(amount: float) -> void:
	_hp = minf(max_hp, _hp + amount)

func _sync_status_ui() -> void:
	if hp_bar:
		hp_bar.max_value = max_hp
		hp_bar.value = _hp

	if stamina_bar:
		var stamina_cap: float = max_stamina + _bonus_max_stamina
		stamina_bar.max_value = stamina_cap
		stamina_bar.value = _stamina

@warning_ignore("shadowed_variable_base_class")
func _set_animtree_condition(name: String, value: bool) -> void:
	var key := "parameters/conditions/%s" % name
	if _animtree_property_names.has(key):
		anim_tree.set(key, value)

func set_control_enabled(enabled: bool) -> void:
	_controls_enabled = enabled

func is_control_enabled() -> bool:
	return _controls_enabled
	
func _rebuild_equipment_bonus() -> void:
	_bonus_attack = 0.0
	_bonus_defense = 0.0
	_bonus_max_stamina = 0.0
	_bonus_max_hp = 0.0

	if _game_state == null:
		return

	var equipped: Dictionary = _game_state.get("equipped")
	for slot in ["weapon", "armor", "ring"]:
		var item_id: String = str(equipped.get(slot, ""))
		if item_id.is_empty():
			continue

		# 1) 读强化等级
		var forge_level: int = 0
		if _game_state.has_method("get_forge_level"):
			forge_level = int(_game_state.call("get_forge_level", item_id))

		# 2) 用强化后加成
		var bonus: Dictionary = EquipmentCatalog.get_forged_bonus(item_id, forge_level)

		# 3) 累加到玩家最终属性
		_bonus_attack += float(bonus.get("attack", 0.0))
		_bonus_defense += float(bonus.get("defense", 0.0))
		_bonus_max_stamina += float(bonus.get("max_stamina", 0.0))
		_bonus_max_hp += float(bonus.get("max_hp", 0.0))

	# 修正当前值避免超过上限
	var stamina_cap: float = max_stamina + _bonus_max_stamina
	_stamina = clampf(_stamina, 0.0, stamina_cap)

	var hp_cap: float = max_hp + _bonus_max_hp
	_hp = clampf(_hp, 0.0, hp_cap)

	_sync_status_ui()

func _on_equipment_changed(_slot: String, _item_id: String) -> void:
	_rebuild_equipment_bonus()
	
func get_hp_display_data() -> Dictionary:
	var total_hp: float = max_hp + _bonus_max_hp
	return {
		"current": _hp,
		"base": max_hp,
		"bonus": _bonus_max_hp,
		"total": total_hp
	}

func get_attack_display_data() -> Dictionary:
	# 这里把 light_attack_damage 当作“基础攻击”
	var base_attack: float = light_attack_damage
	return {
		"base": base_attack,
		"bonus": _bonus_attack,
		"total": base_attack + _bonus_attack
	}
