extends Node3D

@export var player_path: NodePath = NodePath("Player")
@export var hint_label_path: NodePath = NodePath("UI/talking/TalkHint")
@export var panel_path: NodePath = NodePath("UI/talking/DialoguePanel")
@export var dialogue_label_path: NodePath = NodePath("UI/talking/DialoguePanel/DialogueLabel")

# 新增：星露谷聊天面板路径
@export var stardew_chat_panel_path: NodePath = NodePath("UI/talking/StardewChatPanel")

@onready var player: Node3D = get_node(player_path)
@onready var hint_label: Label = get_node(hint_label_path)
@onready var panel: Panel = get_node(panel_path)
@onready var dialogue_label: Label = get_node(dialogue_label_path)
@onready var stardew_chat_panel: StardewChatPanel = get_node(stardew_chat_panel_path)

@export var blacksmith_panel_path: NodePath = NodePath("UI/talking/BlacksmithPanel")
@onready var blacksmith_panel: BlacksmithPanel = get_node(blacksmith_panel_path)

@export var forge_panel_path: NodePath = NodePath("UI/talking/ForgePanel")
@onready var forge_panel: ForgePanel = get_node(forge_panel_path)

var _forge_npc: Node3D = null

var _blacksmith_npc: Node3D = null

var _near_npc: Node3D = null
var _in_dialogue: bool = false
var _current_lines: PackedStringArray = []
var _line_index: int = 0

var _chatting_npc: Node3D = null
var _chat_history: Array[Dictionary] = []
var _chat_busy: bool = false

func _ready() -> void:
	hint_label.visible = false
	panel.visible = false

	stardew_chat_panel.hide_panel()
	stardew_chat_panel.message_submitted.connect(_on_chat_message_submitted)
	stardew_chat_panel.panel_closed.connect(_close_stardew_chat)
	
	blacksmith_panel.hide_panel()
	blacksmith_panel.buy_requested.connect(_on_blacksmith_buy_requested)
	blacksmith_panel.panel_closed.connect(_close_blacksmith_panel)

	forge_panel.hide_panel()
	forge_panel.panel_closed.connect(_close_forge_panel)
	blacksmith_panel.forge_requested.connect(_on_blacksmith_forge_requested)

func _process(_delta: float) -> void:
	if forge_panel.visible:
		hint_label.visible = false
		return
	
	if blacksmith_panel.visible:
		hint_label.visible = false
		return
	
	if _chatting_npc != null:
		hint_label.visible = false
		return
	
	if _in_dialogue:
		hint_label.visible = false
		return
	
	_update_nearest_npc()
	_update_talk_hint()

func _unhandled_input(event: InputEvent) -> void:
	if forge_panel.visible:
		return
	# 铁匠商店打开时，输入由面板自己处理
	if blacksmith_panel.visible:
		return
	# 聊天窗口开启时，输入由聊天面板自己处理
	if _chatting_npc != null:
		return
	if event.is_action_pressed("interact"):
		if not _in_dialogue and _near_npc != null:
			# 1) 铁匠交互（商店/锻造）
			if _near_npc.has_method("has_blacksmith_menu") and bool(_near_npc.call("has_blacksmith_menu")):
				_open_blacksmith_panel(_near_npc)
			# 2) 可输入聊天NPC（村民）
			elif _near_npc.has_method("request_chat_reply"):
				_open_stardew_chat(_near_npc)
			# 3) 普通NPC台词对话
			else:
				_start_dialogue(_near_npc)
		return
	if _in_dialogue and _is_next_dialogue_input(event):
		_next_line()

func _update_nearest_npc() -> void:
	var npcs := get_tree().get_nodes_in_group("npc")
	var best_npc: Node3D = null
	var best_dist := INF

	for n in npcs:
		if not (n is Node3D):
			continue
		var npc := n as Node3D
		var dist := player.global_position.distance_to(npc.global_position)

		var max_dist := 3.0
		var v = npc.get("talk_distance")
		if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
			max_dist = float(v)

		if dist <= max_dist and dist < best_dist:
			best_dist = dist
			best_npc = npc

	_near_npc = best_npc

func _update_talk_hint() -> void:
	if _near_npc == null:
		hint_label.visible = false
		return

	var name_text := str(_near_npc.get("npc_name"))
	hint_label.text = "按 [F] 与 %s 交流" % name_text
	hint_label.visible = true

func _open_stardew_chat(npc: Node3D) -> void:
	_chatting_npc = npc
	_chat_history.clear()
	_chat_busy = false

	if player.has_method("set_control_enabled"):
		player.call("set_control_enabled", false)

	hint_label.visible = false
	panel.visible = false

	var npc_name := str(npc.get("npc_name"))
	stardew_chat_panel.clear_history()
	stardew_chat_panel.show_panel(npc_name)
	stardew_chat_panel.append_npc_message("嗨，今天过得怎么样？")

func _close_stardew_chat() -> void:
	if _chatting_npc == null:
		return

	_chatting_npc = null
	_chat_busy = false
	stardew_chat_panel.hide_panel()

	if player.has_method("set_control_enabled"):
		player.call("set_control_enabled", true)

func _on_chat_message_submitted(text: String) -> void:
	if _chatting_npc == null or _chat_busy:
		return

	var clean_text := text.strip_edges()
	if clean_text.is_empty():
		return

	_chat_busy = true
	stardew_chat_panel.set_waiting(true)
	stardew_chat_panel.append_player_message(clean_text)

	_chat_history.append({"role": "user", "content": clean_text})
	var reply: String = str(await _chatting_npc.request_chat_reply(clean_text, _chat_history))
	_chat_history.append({"role": "assistant", "content": reply})

	stardew_chat_panel.set_waiting(false)
	await stardew_chat_panel.append_npc_message(reply)
	_chat_busy = false

func _start_dialogue(npc: Node3D) -> void:
	_current_lines = PackedStringArray(npc.get("dialogue_lines"))
	if _current_lines.is_empty():
		return

	if player.has_method("set_control_enabled"):
		player.call("set_control_enabled", false)

	_in_dialogue = true
	_line_index = 0
	panel.visible = true
	_show_current_line()

func _show_current_line() -> void:
	if _line_index >= 0 and _line_index < _current_lines.size():
		dialogue_label.text = _current_lines[_line_index]
	else:
		_end_dialogue()

func _next_line() -> void:
	_line_index += 1
	if _line_index >= _current_lines.size():
		_end_dialogue()
	else:
		_show_current_line()

func _end_dialogue() -> void:
	if player.has_method("set_control_enabled"):
		player.call("set_control_enabled", true)

	_in_dialogue = false
	_current_lines = []
	_line_index = 0
	panel.visible = false

func _is_next_dialogue_input(event: InputEvent) -> bool:
	if event.is_action_pressed("dialogue_next"):
		return true
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		return mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT
	return false
	
func _open_blacksmith_panel(npc: Node3D) -> void:
	_blacksmith_npc = npc

	if player.has_method("set_control_enabled"):
		player.call("set_control_enabled", false)

	hint_label.visible = false
	panel.visible = false
	stardew_chat_panel.hide_panel()

	var options: PackedStringArray = PackedStringArray(["商店", "锻造"])
	if npc.has_method("get_blacksmith_options"):
		var raw_options: Variant = npc.call("get_blacksmith_options")
		if raw_options is PackedStringArray:
			options = raw_options

	var shop_items: Array[Dictionary] = []
	if npc.has_method("get_shop_items"):
		var raw_items: Variant = npc.call("get_shop_items")
		if raw_items is Array:
			for v in raw_items:
				if v is Dictionary:
					shop_items.append(v)

	var npc_name: String = str(npc.get("npc_name"))
	blacksmith_panel.open_panel(npc_name, options, shop_items, _get_player_gold())

func _close_blacksmith_panel() -> void:
	blacksmith_panel.hide_panel()
	_blacksmith_npc = null

	if player.has_method("set_control_enabled"):
		player.call("set_control_enabled", true)

func _on_blacksmith_buy_requested(item_id: String) -> void:
	if _blacksmith_npc == null:
		return
	if not _blacksmith_npc.has_method("buy_item"):
		return

	var raw_result: Variant = _blacksmith_npc.call("buy_item", item_id)
	var result: Dictionary = {}
	if raw_result is Dictionary:
		result = raw_result

	var ok: bool = bool(result.get("ok", false))
	var msg: String = str(result.get("message", "购买失败"))

	blacksmith_panel.show_feedback(msg, ok)
	blacksmith_panel.set_gold(_get_player_gold())

func _get_player_gold() -> int:
	var game_state: Node = get_node_or_null("/root/GameState")
	if game_state == null:
		return 0
	return int(game_state.get("gold"))

func _on_blacksmith_forge_requested() -> void:
	if _blacksmith_npc == null:
		return
	_open_forge_panel(_blacksmith_npc)

func _open_forge_panel(npc: Node3D) -> void:
	_forge_npc = npc
	blacksmith_panel.hide_panel()
	forge_panel.open_panel()

func _close_forge_panel() -> void:
	forge_panel.hide_panel()
	# 关锻造后回到铁匠菜单（也可直接完全退出）
	if _blacksmith_npc != null:
		_open_blacksmith_panel(_blacksmith_npc)
