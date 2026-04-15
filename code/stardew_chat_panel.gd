extends Control
class_name StardewChatPanel

signal message_submitted(text: String)
signal panel_closed

@export var title_label_path: NodePath = NodePath("Root/Margin/VBox/Title")
@export var history_path: NodePath = NodePath("Root/Margin/VBox/History")
@export var input_path: NodePath = NodePath("Root/Margin/VBox/InputRow/Input")
@export var send_button_path: NodePath = NodePath("Root/Margin/VBox/InputRow/Send")
@export var waiting_label_path: NodePath = NodePath("Root/Margin/VBox/Waiting")

@export var max_lines: int = 80
@export var npc_typing_interval_sec: float = 0.018

@onready var _title_label: Label = get_node(title_label_path)
@onready var _history: RichTextLabel = get_node(history_path)
@onready var _input: LineEdit = get_node(input_path)
@onready var _send_button: Button = get_node(send_button_path)
@onready var _waiting_label: Label = get_node(waiting_label_path)

var _line_count: int = 0
var _typing_token: int = 0
var _is_waiting: bool = false

func _ready() -> void:
	visible = false
	_history.bbcode_enabled = true
	_history.scroll_following = true
	_waiting_label.visible = false

	_send_button.pressed.connect(_submit_current_text)
	_input.text_submitted.connect(_on_input_text_submitted)

	# 轻量“星露谷风”配色（米黄+木色边框）
	_apply_stardew_style()

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		hide_panel()
		panel_closed.emit()
		get_viewport().set_input_as_handled()

func show_panel(npc_name: String) -> void:
	visible = true
	_title_label.text = "与%s交谈中" % npc_name
	_input.grab_focus()

func hide_panel() -> void:
	visible = false
	_typing_token += 1
	_is_waiting = false
	_waiting_label.visible = false
	_input.editable = true
	_send_button.disabled = false

func clear_history() -> void:
	_history.clear()
	_line_count = 0

func append_player_message(text: String) -> void:
	var safe := text.strip_edges()
	if safe.is_empty():
		return
	_append_line("[color=#355c7d]你：%s[/color]\n" % safe)

func append_npc_message(text: String) -> void:
	var safe := text.strip_edges()
	if safe.is_empty():
		return
	_typing_token += 1
	var local_token := _typing_token
	await _typewriter_append("[color=#6c4f3d]村民：[/color]", safe, local_token)

func set_waiting(waiting: bool) -> void:
	_is_waiting = waiting
	_waiting_label.visible = waiting
	_input.editable = not waiting
	_send_button.disabled = waiting
	if not waiting:
		_input.grab_focus()

func _on_input_text_submitted(_text: String) -> void:
	_submit_current_text()

func _submit_current_text() -> void:
	if _is_waiting:
		return
	var text := _input.text.strip_edges()
	if text.is_empty():
		return
	_input.clear()
	message_submitted.emit(text)

func _append_line(bbcode_line: String) -> void:
	_history.append_text(bbcode_line)
	_line_count += 1
	if _line_count > max_lines:
		# 超限时清空重建，避免长期增长带来的UI开销
		_history.clear()
		_line_count = 0
		_history.append_text("[color=#6c4f3d]（聊天记录已归档）[/color]\n")
		_line_count = 1

func _typewriter_append(prefix_bbcode: String, content: String, token: int) -> void:
	_history.append_text("%s" % prefix_bbcode)
	for i in content.length():
		if token != _typing_token or not visible:
			return
		_history.append_text(content[i])
		await get_tree().create_timer(npc_typing_interval_sec).timeout
	_history.append_text("\n")

func _apply_stardew_style() -> void:
	var panel := get_node_or_null("Root") as PanelContainer
	if panel == null:
		return

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.96, 0.90, 0.76, 0.96)
	sb.border_width_left = 4
	sb.border_width_top = 4
	sb.border_width_right = 4
	sb.border_width_bottom = 4
	sb.border_color = Color(0.45, 0.30, 0.16, 1.0)
	sb.corner_radius_top_left = 8
	sb.corner_radius_top_right = 8
	sb.corner_radius_bottom_right = 8
	sb.corner_radius_bottom_left = 8
	panel.add_theme_stylebox_override("panel", sb)
