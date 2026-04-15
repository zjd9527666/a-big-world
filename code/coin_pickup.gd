extends Node3D

@export var gold_amount: int = 1
@export var pickup_radius: float = 2.2

@onready var area: Area3D = $Area3D

var _player_in_range: Node3D = null

func _ready() -> void:
	add_to_group("coin_pickup")
	if not area.body_entered.is_connected(_on_body_entered):
		area.body_entered.connect(_on_body_entered)
	if not area.body_exited.is_connected(_on_body_exited):
		area.body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node) -> void:
	if body.is_in_group("player"):
		_player_in_range = body as Node3D

func _on_body_exited(body: Node) -> void:
	if body == _player_in_range:
		_player_in_range = null

func _unhandled_input(event: InputEvent) -> void:
	if _player_in_range == null:
		return
	if not event.is_action_pressed("interact"):
		return

	var dist := _player_in_range.global_position.distance_to(global_position)
	if dist > pickup_radius:
		return

	var game_state: Node = get_node_or_null("/root/GameState")
	if game_state and game_state.has_method("add_gold"):
		game_state.call("add_gold", gold_amount)
	get_viewport().set_input_as_handled() # 防止同一按键被其他系统重复处理
	queue_free()
