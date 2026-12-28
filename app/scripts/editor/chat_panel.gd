class_name ChatPanel
extends PanelContainer
## Conversa com o Claude ao lado da cena: a pessoa pede, ele mexe e tudo aparece na vista 3D.

signal closed

const MODELS := [["Opus 5.6", "claude-opus-5-6"], ["Sonnet 5.6", "claude-sonnet-5-6"]]
const WIDTH := 372.0

var chat: ClaudeChat
var log_box: VBoxContainer
var scroll: ScrollContainer
var input: TextEdit
var send_button: Button
var key_box: VBoxContainer
var key_edit: LineEdit
var talk_box: VBoxContainer
var model_select: OptionButton
var status: Label
var keyboard_gap: Control
var _steps: Label          # linha das ações em andamento
var _step_names := PackedStringArray()
var _last_text := ""


func _init(handler: Callable) -> void:
	custom_minimum_size = Vector2(WIDTH, 0)
	chat = ClaudeChat.new()
	chat.handler = handler
	add_child(chat)
	chat.said.connect(_on_said)
	chat.acted.connect(_on_acted)
	chat.ended.connect(_on_ended)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	add_child(v)
	var head := HBoxContainer.new()
	var title := Label.new()
	title.text = "Claude"
	title.add_theme_font_size_override("font_size", 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	model_select = OptionButton.new()
	for m in MODELS:
		model_select.add_item(m[0])
	model_select.custom_minimum_size = Vector2(0, 44)
	model_select.focus_mode = Control.FOCUS_NONE
	model_select.item_selected.connect(_pick_model)
	head.add_child(model_select)
	head.add_child(_icon("plus", tr("CHAT_NEW"), new_chat))
	head.add_child(_icon("close", "", func(): closed.emit()))
	v.add_child(head)

	key_box = VBoxContainer.new()
	key_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	key_box.add_theme_constant_override("separation", 8)
	_text(key_box, tr("CHAT_KEY_INTRO"))
	key_edit = LineEdit.new()
	key_edit.secret = true
	key_edit.placeholder_text = "sk-ant-…"
	key_edit.custom_minimum_size = Vector2(0, 48)
	key_box.add_child(key_edit)
	var save := Button.new()
	save.text = tr("CHAT_KEY_SAVE")
	save.custom_minimum_size = Vector2(0, 48)
	save.pressed.connect(_save_key)
	key_box.add_child(save)
	_text(key_box, tr("CHAT_KEY_SAFE" if Secrets.protected() else "CHAT_KEY_PLAIN"), Color(1, 1, 1, 0.55))
	v.add_child(key_box)

	talk_box = VBoxContainer.new()
	talk_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	talk_box.add_theme_constant_override("separation", 8)
	v.add_child(talk_box)
	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	talk_box.add_child(scroll)
	log_box = VBoxContainer.new()
	log_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_box.add_theme_constant_override("separation", 10)
	scroll.add_child(log_box)
	status = Label.new()
	status.add_theme_font_size_override("font_size", 13)
	status.add_theme_color_override("font_color", Color(1, 1, 1, 0.5))
	talk_box.add_child(status)
	input = TextEdit.new()
	input.placeholder_text = tr("CHAT_HINT")
	input.custom_minimum_size = Vector2(0, 84)
	input.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	input.gui_input.connect(_on_input_key)
	talk_box.add_child(input)
	var row := HBoxContainer.new()
	var change := Button.new()
	change.text = tr("CHAT_KEY_CHANGE")
	change.focus_mode = Control.FOCUS_NONE
	change.custom_minimum_size = Vector2(0, 48)
	change.pressed.connect(func(): if not chat.busy: _show_key(true))
	row.add_child(change)
	send_button = Button.new()
	send_button.custom_minimum_size = Vector2(0, 48)
	send_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	send_button.focus_mode = Control.FOCUS_NONE
	send_button.pressed.connect(_press_send)
	row.add_child(send_button)
	talk_box.add_child(row)
	keyboard_gap = Control.new()
	v.add_child(keyboard_gap)

	var cfg := ConfigFile.new()
	if cfg.load("user://chat.cfg") == OK:
		var saved := String(cfg.get_value("chat", "model", MODELS[0][1]))
		for i in MODELS.size():
			if MODELS[i][1] == saved:
				model_select.select(i)
	chat.model = MODELS[model_select.selected][1]
	_show_key(Secrets.read("claude_key") == "")
	new_chat()


## O teclado do iPad cobre a parte de baixo da tela: sobe o campo de texto acima dele.
func _process(_d: float) -> void:
	if not visible:
		return
	var kb := 0.0
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		kb = DisplayServer.virtual_keyboard_get_height()
	var gap := 0.0
	if kb > 0.0:
		var win := float(DisplayServer.window_get_size().y)
		var screen := get_viewport_rect().size.y
		var bottom := get_global_rect().end.y
		gap = max(0.0, bottom - (screen - kb * screen / max(win, 1.0)))
	if abs(keyboard_gap.custom_minimum_size.y - gap) > 1.0:
		keyboard_gap.custom_minimum_size.y = gap
		_to_end()


func _icon(icon: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	b.icon = Icons.tex(icon)
	b.tooltip_text = tip
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_constant_override("icon_max_width", 22)
	b.custom_minimum_size = Vector2(46, 44)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	return b


func _text(parent: Control, text: String, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size = Vector2(120, 0)
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


func _show_key(on: bool) -> void:
	key_box.visible = on
	talk_box.visible = not on
	key_edit.text = ""


func _save_key() -> void:
	var k := key_edit.text.strip_edges()
	if k != "":
		var err := Secrets.write("claude_key", k)
		if err != "":
			status.text = err
	_show_key(Secrets.read("claude_key") == "")


func _pick_model(i: int) -> void:
	if chat.busy:
		for j in MODELS.size():
			if MODELS[j][1] == chat.model:
				model_select.select(j)
		return
	chat.model = MODELS[i][1]
	var cfg := ConfigFile.new()
	cfg.set_value("chat", "model", chat.model)
	cfg.save("user://chat.cfg")
	if not chat.is_empty():
		new_chat()   # o modelo não muda no meio de uma conversa


func new_chat() -> void:
	if chat.busy:
		return
	chat.clear()
	for c in log_box.get_children():
		log_box.remove_child(c)
		c.queue_free()
	_steps = null
	_text(log_box, tr("CHAT_WELCOME"), Color(1, 1, 1, 0.6))
	_refresh()


func _refresh() -> void:
	send_button.text = tr("CHAT_STOP") if chat.busy else tr("CHAT_SEND")
	model_select.disabled = chat.busy
	var c := chat.cost()
	status.text = tr("CHAT_WORKING") if chat.busy else ""
	if c > 0.0005:
		status.text += (" · " if status.text != "" else "") + tr("CHAT_COST") % c


func _on_input_key(ev: InputEvent) -> void:
	# com teclado: Enter envia, Shift+Enter quebra a linha. No teclado da tela, Enter quebra a linha.
	if ev is InputEventKey and ev.pressed and ev.keycode in [KEY_ENTER, KEY_KP_ENTER] and not ev.shift_pressed and OS.has_feature("pc"):
		input.accept_event()
		if not chat.busy:
			_press_send()


func _press_send() -> void:
	if chat.busy:
		chat.stop()
		return
	var text := input.text.strip_edges()
	if text == "":
		return
	var key := Secrets.read("claude_key")
	if key == "":
		_show_key(true)
		return
	_last_text = text
	input.text = ""
	var box := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#30343d")
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(10)
	box.add_theme_stylebox_override("panel", sb)
	log_box.add_child(box)
	_text(box, text)
	_steps = null
	chat.send(text, key)
	_refresh()
	_to_end()


func _on_said(text: String) -> void:
	_steps = null
	_text(log_box, text)
	_refresh()
	_to_end()


func _on_acted(tool: String, ok: bool) -> void:
	if _steps == null:
		_step_names.clear()
		_steps = _text(log_box, "", Color("#ffd166"))
		_steps.add_theme_font_size_override("font_size", 14)
	_step_names.append(tool.replace("_", " ") + ("" if ok else " ✗"))
	# junta repetidos: "animar elemento ×3"
	var out := PackedStringArray()
	var i := 0
	while i < _step_names.size():
		var n := 1
		while i + n < _step_names.size() and _step_names[i + n] == _step_names[i]:
			n += 1
		out.append(_step_names[i] + (" ×%d" % n if n > 1 else ""))
		i += n
	_steps.text = " · ".join(out)
	_refresh()
	_to_end()


func _on_ended(error: String) -> void:
	if error != "":
		_text(log_box, error, Color("#ff9b8a"))
		if chat.is_empty() and input.text == "":
			input.text = _last_text
	_steps = null
	_refresh()
	_to_end()


func _to_end() -> void:
	if not is_inside_tree():
		return
	for i in 2:
		await get_tree().process_frame
	scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)
