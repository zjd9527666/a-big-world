extends Node3D

signal reply_ready(ok: bool, text: String)

@export var npc_name: String = "村民"
@export var talk_distance: float = 3.0

@export var deepseek_api_key: String = ""
@export var deepseek_model: String = "deepseek-chat"
@export var deepseek_url: String = "https://api.deepseek.com/chat/completions"

@export_multiline var ai_system_prompt: String = "你是一个友善的村民，
城外贼寇作乱城里人已经不剩多少了，
你的父母已经去世，现在和旁边的铁匠相依为命，说话自然、口语化、中文回复。每次回复1~2句。"
@export var max_history_rounds: int = 8

@onready var _http: HTTPRequest = HTTPRequest.new()

var _requesting: bool = false

func _ready() -> void:
	add_to_group("npc")
	add_child(_http)
	_http.request_completed.connect(_on_http_completed)

# 给 DialogueController 调用：玩家输入一句，村民回一句
func request_chat_reply(player_text: String, chat_history: Array[Dictionary]) -> String:
	if _requesting:
		return "我在想上一句呢，稍等一下。"

	var input_text := player_text.strip_edges()
	if input_text.is_empty():
		return "你想聊点什么？"

	if deepseek_api_key.strip_edges().is_empty():
		return "我今天有点迷糊，改天再好好聊。"

	_requesting = true

	var messages: Array[Dictionary] = []
	messages.append({"role": "system", "content": ai_system_prompt})

	# 只带最近N轮历史，控制 token 与性能
	var start_index := maxi(0, chat_history.size() - max_history_rounds * 2)
	for i in range(start_index, chat_history.size()):
		var m := chat_history[i]
		if not m.has("role") or not m.has("content"):
			continue
		messages.append({
			"role": str(m["role"]),
			"content": str(m["content"])
		})

	messages.append({"role": "user", "content": input_text})

	var body := {
		"model": deepseek_model,
		"messages": messages,
		"temperature": 0.9,
		"max_tokens": 120
	}

	var headers := PackedStringArray([
		"Content-Type: application/json",
		"Authorization: Bearer %s" % deepseek_api_key.strip_edges()
	])

	var err := _http.request(
		deepseek_url,
		headers,
		HTTPClient.METHOD_POST,
		JSON.stringify(body)
	)

	if err != OK:
		_requesting = false
		return "网络不太顺，等会儿再聊。"

	var result := await _wait_reply_with_timeout(15.0)
	_requesting = false
	return result

func _wait_reply_with_timeout(timeout_sec: float) -> String:
	var timeout_timer := get_tree().create_timer(timeout_sec)
	while timeout_timer.time_left > 0.0:
		var data: Array = await reply_ready
		if data.size() < 2:
			return "我刚刚走神了，你再说一次。"

		var ok: bool = bool(data[0])
		var text: String = str(data[1])
		if ok:
			return text
		return "我刚刚走神了，你再说一次。"
	return "我这会儿没听清，过一会儿再聊吧。"

func _on_http_completed(result: int, response_code: int, _headers: PackedStringArray, response_body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS:
		reply_ready.emit(false, "network_error")
		return

	if response_code < 200 or response_code >= 300:
		reply_ready.emit(false, "http_error")
		return

	var text := response_body.get_string_from_utf8()
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		reply_ready.emit(false, "parse_error")
		return

	var choices = data.get("choices", [])
	if not (choices is Array) or choices.is_empty():
		reply_ready.emit(false, "empty_choices")
		return

	var msg = choices[0].get("message", {})
	var content := str(msg.get("content", "")).strip_edges()
	if content.is_empty():
		reply_ready.emit(false, "empty_content")
		return

	reply_ready.emit(true, content)
