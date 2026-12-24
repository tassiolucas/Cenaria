class_name AiPanel
extends PopupPanel
## "Criar com IA": descreve um objeto e ele entra na cena.
## Dois caminhos:
##  - Claude direto: o app fala com a API da Anthropic e o Claude monta o objeto com formas simples.
##    Não precisa de servidor; basta a chave da API.
##  - Servidor com Blender: o serviço do Cenaria (pasta server/) gera um .glb no Blender.
## As chaves ficam guardadas só neste aparelho (user://settings.cfg).

signal model_ready(path: String)
signal parts_ready(title: String, parts: Array, prompt: String)

const SETTINGS := "user://settings.cfg"
const MODES := ["claude", "server"]
const PROVIDERS := ["claude", "openai", "demo"]
const CLAUDE_MODEL := "claude-sonnet-5-6"
const SHAPES := ["box", "sphere", "cylinder", "cone", "capsule"]
const MAX_PARTS := 80
const SYSTEM_PROMPT := """You model 3D objects for a film previs app out of primitive shapes.
Reply with ONLY one JSON object, no prose and no code fences:
{"name": "<short object name, in the language of the request>",
 "parts": [{"shape": "box"|"sphere"|"cylinder"|"cone"|"capsule", "size": [x, y, z], "pos": [x, y, z], "rot": [x, y, z], "color": "#rrggbb"}]}
Rules:
- Units are meters, at real-world scale. Y is up.
- The object stands on the ground: its lowest point is at y = 0, and it is centered on x = 0 and z = 0. Its front faces +Z.
- "size" is the full extent of the part along its own axes before rotation. A cylinder, cone or capsule has its axis on Y; a cone points up.
- "pos" is the center of the part. "rot" is in degrees, Euler angles applied in Y, X, Z order; omit it when zero.
- Use 3 to 60 parts. Low-poly look with flat colors; give each material its own color.
- Parts must touch or overlap so the object reads as one solid thing."""

## Endereço da API. Só muda em teste (servidor de mentira local).
var api_base := "https://api.anthropic.com"

var mode_select: OptionButton
var claude_box: VBoxContainer
var server_box: VBoxContainer
var claude_key_edit: LineEdit
var claude_model_edit: LineEdit
var url_edit: LineEdit
var key_edit: LineEdit
var provider_select: OptionButton
var token_edit: LineEdit
var model_edit: LineEdit
var prompt_edit: TextEdit
var _caret_step := 0
var _caret_timer: Timer
var go_button: Button
var status: Label
var busy := false


func _init() -> void:
	wrap_controls = true
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(620, 0)
	v.add_theme_constant_override("separation", 8)
	add_child(v)
	var head := HBoxContainer.new()
	var title := Label.new()
	title.text = tr("AI_TITLE")
	title.add_theme_font_size_override("font_size", 22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close := Button.new()
	close.icon = Icons.tex("close")
	close.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.add_theme_constant_override("icon_max_width", 22)
	close.custom_minimum_size = Vector2(48, 44)
	close.pressed.connect(hide)
	head.add_child(close)
	v.add_child(head)
	prompt_edit = TextEdit.new()
	prompt_edit.placeholder_text = tr("AI_PROMPT_HINT")
	prompt_edit.custom_minimum_size = Vector2(0, 110)
	prompt_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	v.add_child(prompt_edit)
	# mover o cursor pelo texto: no iPad as setas do teclado físico não chegam ao campo
	var carets := HBoxContainer.new()
	carets.add_theme_constant_override("separation", 8)
	var hint := Label.new()
	hint.text = tr("AI_CARET")
	hint.add_theme_color_override("font_color", Color("#9aa5b1"))
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	carets.add_child(hint)
	for step in [[-1000, "caret_l", true], [-1, "caret_l", false], [1, "caret_r", false], [1000, "caret_r", true]]:
		var cb := Button.new()
		cb.icon = Icons.tex(step[1])
		cb.text = "|" if step[2] else ""
		cb.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT if step[0] > 0 and step[2] else HORIZONTAL_ALIGNMENT_LEFT
		if not step[2]:
			cb.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cb.add_theme_constant_override("icon_max_width", 20)
		cb.custom_minimum_size = Vector2(56, 44)
		cb.focus_mode = Control.FOCUS_NONE   # o teclado continua aberto e o campo continua com o foco
		cb.button_down.connect(_caret_hold.bind(step[0]))
		cb.button_up.connect(func(): _caret_step = 0)
		carets.add_child(cb)
	v.add_child(carets)
	_caret_timer = Timer.new()
	_caret_timer.timeout.connect(_caret_tick)
	add_child(_caret_timer)
	go_button = Button.new()
	go_button.text = tr("AI_GENERATE")
	go_button.icon = Icons.tex("sparkle", Icons.YELLOW)
	go_button.add_theme_constant_override("icon_max_width", 22)
	go_button.custom_minimum_size = Vector2(0, 52)
	go_button.pressed.connect(generate)
	v.add_child(go_button)
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size = Vector2(600, 0)
	status.add_theme_color_override("font_color", Color("#ffd166"))
	v.add_child(status)
	v.add_child(HSeparator.new())
	_caption(v, "AI_MODE")
	mode_select = OptionButton.new()
	mode_select.custom_minimum_size = Vector2(0, 44)
	mode_select.add_item(tr("AI_MODE_CLAUDE"))
	mode_select.add_item(tr("AI_MODE_SERVER"))
	mode_select.item_selected.connect(func(_i): _show_mode())
	v.add_child(mode_select)

	claude_box = VBoxContainer.new()
	v.add_child(claude_box)
	claude_key_edit = _field(claude_box, "AI_CLAUDE_KEY", "sk-ant-…", true)
	var help := _caption(claude_box, "AI_CLAUDE_KEY_HELP")
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.custom_minimum_size = Vector2(600, 0)
	help.add_theme_color_override("font_color", Color(1, 1, 1, 0.5))
	claude_model_edit = _field(claude_box, "AI_MODEL", CLAUDE_MODEL)

	server_box = VBoxContainer.new()
	v.add_child(server_box)
	url_edit = _field(server_box, "AI_SERVER", "https://ia.seudominio.com")
	key_edit = _field(server_box, "AI_SERVER_KEY", "", true)
	_caption(server_box, "AI_PROVIDER")
	provider_select = OptionButton.new()
	provider_select.custom_minimum_size = Vector2(0, 44)
	for p in ["Claude (Anthropic)", "OpenAI", tr("AI_DEMO")]:
		provider_select.add_item(p)
	server_box.add_child(provider_select)
	token_edit = _field(server_box, "AI_TOKEN", "", true)
	model_edit = _field(server_box, "AI_MODEL", tr("AI_MODEL_HINT"))
	_load()
	_show_mode()


func _caption(parent: Control, label_key: String) -> Label:
	var l := Label.new()
	l.text = tr(label_key)
	l.add_theme_font_size_override("font_size", 14)
	parent.add_child(l)
	return l


func _field(parent: Control, label_key: String, placeholder: String, secret := false) -> LineEdit:
	_caption(parent, label_key)
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.secret = secret
	e.custom_minimum_size = Vector2(0, 44)
	parent.add_child(e)
	return e


func _show_mode() -> void:
	claude_box.visible = mode_select.selected == 0
	server_box.visible = mode_select.selected == 1
	# a janela encolhe para o conteúdo do modo escolhido
	child_controls_changed()
	reset_size()


func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) != OK:
		return
	mode_select.select(max(MODES.find(cfg.get_value("ai", "mode", "claude")), 0))
	claude_key_edit.text = cfg.get_value("ai", "claude_key", "")
	claude_model_edit.text = cfg.get_value("ai", "claude_model", "")
	url_edit.text = cfg.get_value("ai", "url", "")
	key_edit.text = cfg.get_value("ai", "key", "")
	token_edit.text = cfg.get_value("ai", "token", "")
	model_edit.text = cfg.get_value("ai", "model", "")
	provider_select.select(max(PROVIDERS.find(cfg.get_value("ai", "provider", "claude")), 0))


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("ai", "mode", MODES[mode_select.selected])
	cfg.set_value("ai", "claude_key", claude_key_edit.text.strip_edges())
	cfg.set_value("ai", "claude_model", claude_model_edit.text.strip_edges())
	cfg.set_value("ai", "url", url_edit.text.strip_edges())
	cfg.set_value("ai", "key", key_edit.text)
	cfg.set_value("ai", "token", token_edit.text)
	cfg.set_value("ai", "model", model_edit.text.strip_edges())
	cfg.set_value("ai", "provider", PROVIDERS[provider_select.selected])
	cfg.save(SETTINGS)


func generate() -> void:
	if busy:
		return
	var direct := mode_select.selected == 0
	var provider: String = PROVIDERS[provider_select.selected]
	if prompt_edit.text.strip_edges().length() < 2:
		status.text = tr("AI_MISSING_PROMPT")
		return
	if direct and claude_key_edit.text.strip_edges() == "":
		status.text = tr("AI_MISSING_KEY")
		return
	if not direct and (url_edit.text.strip_edges() == "" or (provider != "demo" and token_edit.text.strip_edges() == "")):
		status.text = tr("AI_MISSING")
		return
	_save()
	busy = true
	go_button.disabled = true
	var error := ""
	if direct:
		error = await _run_claude()
	else:
		error = await _run(provider)
	busy = false
	go_button.disabled = false
	status.text = error


# ---------------------------------------------------------------- Claude direto

func _run_claude() -> String:
	status.text = tr("AI_STEP_MODEL")
	var prompt := prompt_edit.text.strip_edges()
	var model := claude_model_edit.text.strip_edges()
	var body := JSON.stringify({
		"model": model if model != "" else CLAUDE_MODEL,
		"max_tokens": 8000,
		"system": SYSTEM_PROMPT,
		"messages": [{"role": "user", "content": prompt}],
	})
	var http := HTTPRequest.new()
	http.timeout = 180
	add_child(http)
	var headers := PackedStringArray(["x-api-key: " + claude_key_edit.text.strip_edges(), "anthropic-version: 2023-06-01", "content-type: application/json"])
	if http.request(api_base + "/v1/messages", headers, HTTPClient.METHOD_POST, body) != OK:
		http.queue_free()
		return tr("AI_NO_CLAUDE")
	var res: Array = await http.request_completed
	http.queue_free()
	if res[0] != HTTPRequest.RESULT_SUCCESS:
		return tr("AI_NO_CLAUDE")
	var parsed = JSON.parse_string(res[3].get_string_from_utf8())
	if res[1] != 200:
		var why := ""
		if parsed is Dictionary and parsed.get("error") is Dictionary:
			why = String(parsed.error.get("message", ""))
		if res[1] == 401:
			return tr("AI_BAD_KEY")
		return "%s (%d) %s" % [tr("AI_CLAUDE_REFUSED"), res[1], why]
	var text := ""
	if parsed is Dictionary and parsed.get("content") is Array:
		for block in parsed.content:
			if block is Dictionary and block.get("type", "") == "text":
				text += String(block.get("text", ""))
	var m := parse_model(text)
	if m.error != "":
		return tr("AI_BAD_ANSWER")
	parts_ready.emit(m.name, m.parts, prompt)
	return ""


## Valida a resposta da IA na entrada: só passam formas conhecidas, números finitos e dentro de limites.
## Devolve {"name", "parts", "error"}.
static func parse_model(text: String) -> Dictionary:
	var a := text.find("{")
	var b := text.rfind("}")
	if a < 0 or b <= a:
		return {"name": "", "parts": [], "error": "sem JSON"}
	var parsed = JSON.parse_string(text.substr(a, b - a + 1))
	if not parsed is Dictionary or not parsed.get("parts") is Array:
		return {"name": "", "parts": [], "error": "JSON fora do formato"}
	var parts := []
	for raw in parsed.parts:
		if parts.size() >= MAX_PARTS:
			break
		if not raw is Dictionary or not String(raw.get("shape", "")) in SHAPES:
			continue
		var size = _vec(raw.get("size"), 0.002, 200.0)
		var pos = _vec(raw.get("pos", [0, 0, 0]), -500.0, 500.0)
		var rot = _vec(raw.get("rot", [0, 0, 0]), -3600.0, 3600.0)
		if size == null or pos == null or rot == null:
			continue
		var color := Color.from_string(String(raw.get("color", "")), Color("#9aa5b1"))
		parts.append({"shape": String(raw.shape), "size": size, "pos": pos, "rot": rot, "color": "#" + color.to_html(false)})
	if parts.is_empty():
		return {"name": "", "parts": [], "error": "sem partes válidas"}
	var title := String(parsed.get("name", "")).strip_edges().left(60)
	return {"name": title if title != "" else "Objeto", "parts": parts, "error": ""}


static func _vec(v, lo: float, hi: float):
	if (v is float or v is int) and lo > 0.0:
		v = [v, v, v]
	if not v is Array or v.size() != 3:
		return null
	var out := []
	for n in v:
		if not (n is float or n is int) or is_nan(n) or is_inf(n):
			return null
		out.append(snappedf(clamp(float(n), lo, hi), 0.0001))
	return out


# ---------------------------------------------------------------- servidor com Blender

## Uma chamada ao serviço. Devolve [código HTTP (0 = sem conexão), corpo].
func _call(method: HTTPClient.Method, path: String, body := "", with_token := false) -> Array:
	var http := HTTPRequest.new()
	http.timeout = 60
	add_child(http)
	var headers := PackedStringArray(["Authorization: Bearer " + key_edit.text, "Content-Type: application/json"])
	if with_token:
		headers.append("X-Provider-Key: " + token_edit.text.strip_edges())
	if http.request(url_edit.text.strip_edges().trim_suffix("/") + path, headers, method, body) != OK:
		http.queue_free()
		return [0, PackedByteArray()]
	var res: Array = await http.request_completed
	http.queue_free()
	return [res[1] if res[0] == HTTPRequest.RESULT_SUCCESS else 0, res[3]]


static func _detail(body: PackedByteArray) -> String:
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	return String(parsed.get("detail", "")) if parsed is Dictionary else ""


func _run(provider: String) -> String:
	status.text = tr("AI_SENDING")
	var body := JSON.stringify({"prompt": prompt_edit.text.strip_edges(), "provider": provider, "model": model_edit.text.strip_edges()})
	var res: Array = await _call(HTTPClient.METHOD_POST, "/v1/generate", body, true)
	if res[0] == 0:
		return tr("AI_NO_SERVER")
	if res[0] != 200:
		return "%s (%d) %s" % [tr("AI_REFUSED"), res[0], _detail(res[1])]
	var job: String = JSON.parse_string(res[1].get_string_from_utf8()).get("job_id", "")
	for i in 240:
		await get_tree().create_timer(1.5).timeout
		res = await _call(HTTPClient.METHOD_GET, "/v1/jobs/" + job)
		if res[0] != 200:
			return tr("AI_NO_SERVER")
		var st: Dictionary = JSON.parse_string(res[1].get_string_from_utf8())
		if st.status == "error":
			return st.get("error", "erro")
		if st.status == "done":
			res = await _call(HTTPClient.METHOD_GET, "/v1/jobs/%s/model.glb" % job)
			if res[0] != 200 or res[1].size() < 12:
				return tr("AI_NO_SERVER")
			DirAccess.make_dir_recursive_absolute("user://assets")
			var path := "user://assets/ia_%s.glb" % job
			var f := FileAccess.open(path, FileAccess.WRITE)
			f.store_buffer(res[1])
			f.close()
			model_ready.emit(path)
			return ""
		status.text = tr("AI_STEP_BLENDER") if st.get("step", "") == "blender" else tr("AI_STEP_MODEL")
	return tr("AI_TIMEOUT")


# ---------------------------------------------------------------- cursor do texto

## Anda com o cursor do pedido: `step` caracteres (negativo volta). Passa de uma linha para a outra.
func move_caret(step: int) -> void:
	var line := prompt_edit.get_caret_line()
	var col := prompt_edit.get_caret_column()
	var n: int = abs(step)
	while n > 0:
		var length := prompt_edit.get_line(line).length()
		if step < 0:
			if col > 0:
				var d: int = min(n, col)
				col -= d
				n -= d
			elif line > 0:
				line -= 1
				col = prompt_edit.get_line(line).length()
				n -= 1
			else:
				break
		else:
			if col < length:
				var d: int = min(n, length - col)
				col += d
				n -= d
			elif line < prompt_edit.get_line_count() - 1:
				line += 1
				col = 0
				n -= 1
			else:
				break
	prompt_edit.deselect()
	prompt_edit.set_caret_line(line)
	prompt_edit.set_caret_column(col)
	if not prompt_edit.has_focus():
		prompt_edit.grab_focus()


func _caret_hold(step: int) -> void:
	_caret_step = step
	move_caret(step)
	_caret_timer.start(0.4)   # segurar repete


func _caret_tick() -> void:
	if _caret_step == 0:
		_caret_timer.stop()
		return
	move_caret(_caret_step)
	_caret_timer.start(0.06)
