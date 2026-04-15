extends Node3D

# 刷新的信号（可选，用于UI提示）
signal respawn_scheduled(delay_sec: float)
signal enemies_refilled(current_count: int)

@export var enemy_scene: PackedScene
@export_range(1, 200, 1) var target_enemy_count: int = 6
@export_range(1.0, 600.0, 1.0) var respawn_delay_sec: float = 60.0

# 生成区域：以本节点为中心的矩形区域（XZ平面，单位米）
@export var spawn_area_size: Vector2 = Vector2(20.0, 20.0)

# 生成后挂载到哪个节点（建议指向 EnemySpawner/SpawnedEnemies）
@export var spawn_parent_path: NodePath = NodePath("SpawnedEnemies")

# 初始是否立刻补满
@export var spawn_on_ready: bool = true

var _alive_enemies: Array[Node3D] = []
var _respawn_timer: Timer

@onready var _spawn_parent: Node = get_node_or_null(spawn_parent_path)

func _ready() -> void:
	randomize()

	if enemy_scene == null:
		push_error("enemy_scene 未设置，EnemySpawner 无法工作")
		return

	if _spawn_parent == null:
		_spawn_parent = self

	_respawn_timer = Timer.new()
	_respawn_timer.one_shot = true
	_respawn_timer.timeout.connect(_on_respawn_timer_timeout)
	add_child(_respawn_timer)

	if spawn_on_ready:
		_fill_to_target()

func _fill_to_target() -> void:
	_cleanup_invalid_refs()

	var need := target_enemy_count - _alive_enemies.size()
	if need <= 0:
		return

	for i in range(need):
		_spawn_one_enemy()

	enemies_refilled.emit(_alive_enemies.size())

func _spawn_one_enemy() -> void:
	var inst := enemy_scene.instantiate()
	if inst == null:
		push_error("enemy_scene 实例化失败")
		return
	if not (inst is Node3D):
		push_error("enemy_scene 根节点必须是 Node3D")
		inst.queue_free()
		return

	var enemy := inst as Node3D
	var spawn_pos := _get_random_spawn_position()
	var spawn_yaw := randf_range(-PI, PI)
	# 先设置本地变换，避免 _ready 时拿到错误巡逻中心
	enemy.position = _spawn_parent.to_local(spawn_pos)
	enemy.rotation.y = spawn_yaw
	_spawn_parent.add_child(enemy)
	# 明确把巡逻中心设为出生点，防止所有敌人共享中心
	if enemy.has_method("set_patrol_center"):
		enemy.call("set_patrol_center", spawn_pos)

	_alive_enemies.append(enemy)

	# 敌人离场（死亡 queue_free / 手动删除）时统计减少
	enemy.tree_exiting.connect(_on_enemy_tree_exiting.bind(enemy), CONNECT_ONE_SHOT)

func _get_random_spawn_position() -> Vector3:
	var half_x := spawn_area_size.x * 0.5
	var half_z := spawn_area_size.y * 0.5

	var x := randf_range(-half_x, half_x)
	var z := randf_range(-half_z, half_z)

	# 以 EnemySpawner 的位置为区域中心
	return global_position + Vector3(x, 0.0, z)

func _on_enemy_tree_exiting(enemy: Node3D) -> void:
	_remove_enemy_ref(enemy)

	# 数量下降后，启动1分钟补刷计时（仅启动一次，避免重复计时）
	if _alive_enemies.size() < target_enemy_count and _respawn_timer.is_stopped():
		_respawn_timer.start(respawn_delay_sec)
		respawn_scheduled.emit(respawn_delay_sec)

func _on_respawn_timer_timeout() -> void:
	_fill_to_target()

	# 如果补刷后依然不足（极端情况），继续排下一轮
	if _alive_enemies.size() < target_enemy_count:
		_respawn_timer.start(respawn_delay_sec)
		respawn_scheduled.emit(respawn_delay_sec)

func _remove_enemy_ref(enemy: Node3D) -> void:
	for i in range(_alive_enemies.size() - 1, -1, -1):
		if _alive_enemies[i] == enemy:
			_alive_enemies.remove_at(i)
			return

func _cleanup_invalid_refs() -> void:
	for i in range(_alive_enemies.size() - 1, -1, -1):
		if not is_instance_valid(_alive_enemies[i]):
			_alive_enemies.remove_at(i)
