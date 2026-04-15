extends SpringArm3D

@export var event_delta: float = 0.01

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _input(event: InputEvent) -> void:
	# 背包打开时，不处理Tab切换，也不处理镜头
	if _is_inventory_open():
		return

	# Tab: 仅在背包关闭时切换鼠标显示
	if event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.pressed and not key_event.echo and key_event.keycode == KEY_TAB:
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			else:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return

	# 鼠标可见时不转镜头（比如按了Tab显示鼠标）
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return

	if event is InputEventMouseMotion:
		var mouse_delta: Vector2 = (event as InputEventMouseMotion).relative
		rotation.y -= mouse_delta.x * event_delta
		rotation.x -= mouse_delta.y * event_delta
		rotation.x = clamp(rotation.x, -PI / 2.0, PI / 4.0)

func _is_inventory_open() -> bool:
	var ui := get_tree().current_scene.get_node_or_null("UI")
	if ui == null:
		return false
	var inventory := ui.get_node_or_null("inventory_layer") as Control
	return inventory != null and inventory.visible
