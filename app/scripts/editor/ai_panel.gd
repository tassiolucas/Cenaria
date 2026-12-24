class_name AiPanel
extends PopupPanel
## "Gerar com IA": manda o pedido ao serviço do Cenaria (no seu servidor), acompanha e baixa o .glb.
## O token do provedor fica guardado só neste aparelho (user://settings.cfg) e viaja só para o seu servidor.

signal model_ready(path: String)

const SETTINGS := "user://settings.cfg"
const PROVIDERS := ["claude", "openai", "demo"]

var url_edit: LineEdit
var key_edit: LineEdit
var provider_select: OptionButton
var token_edit: LineEdit
var model_edit: LineEdit
var prompt_edit: TextEdit
var go_button: Button
var status: Label
var busy := false


func _init() -> void:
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
	go_button = Button.new()
	go_button.text = tr("AI_GENERATE")
	go_button.custom_minimum_size = Vector2(0, 52)
	go_button.pressed.connect(generate)
	v.add_child(go_button)
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_color_override("font_color", Color("#ffd166"))
	v.add_child(status)
	v.add_child(HSeparator.new())
	url_edit = _field(v, "AI_SERVER", "https://ia.seudominio.com")
	key_edit = _field(v, "AI_SERVER_KEY", "", true)
	var pl := Label.new()
	pl.text = tr("AI_PROVIDER")
	pl.add_theme_font_size_override("font_size", 14)
	v.add_child(pl)
	provider_select = OptionButton.new()
	provider_select.custom_minimum_size = Vector2(0, 44)
	for p in ["Claude (Anthropic)", "OpenAI", tr("AI_DEMO")]:
		provider_select.add_item(p)
	v.add_child(provider_select)
	token_edit = _field(v, "AI_TOKEN", "", true)
	model_edit = _field(v, "AI_MODEL", tr("AI_MODEL_HINT"))
	_load()


func _field(parent: Control, label_key: String, placeholder: String, secret := false) -> LineEdit:
	var l := Label.new()
	l.text = tr(label_key)
	l.add_theme_font_size_override("font_size", 14)
	parent.add_child(l)
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.secret = secret
	e.custom_minimum_size = Vector2(0, 44)
	parent.add_child(e)
	return e


func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) != OK:
		return
	url_edit.text = cfg.get_value("ai", "url", "")
	key_edit.text = cfg.get_value("ai", "key", "")
	token_edit.text = cfg.get_value("ai", "token", "")
	model_edit.text = cfg.get_value("ai", "model", "")
	provider_select.select(max(PROVIDERS.find(cfg.get_value("ai", "provider", "claude")), 0))


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("ai", "url", url_edit.text.strip_edges())
	cfg.set_value("ai", "key", key_edit.text)
	cfg.set_value("ai", "token", token_edit.text)
	cfg.set_value("ai", "model", model_edit.text.strip_edges())
	cfg.set_value("ai", "provider", PROVIDERS[provider_select.selected])
	cfg.save(SETTINGS)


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


func generate() -> void:
	if busy:
		return
	var provider: String = PROVIDERS[provider_select.selected]
	if prompt_edit.text.strip_edges().length() < 2 or url_edit.text.strip_edges() == "" or (provider != "demo" and token_edit.text.strip_edges() == ""):
		status.text = tr("AI_MISSING")
		return
	_save()
	busy = true
	go_button.disabled = true
	var error := await _run(provider)
	busy = false
	go_button.disabled = false
	if error != "":
		status.text = error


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
			status.text = ""
			model_ready.emit(path)
			return ""
		status.text = tr("AI_STEP_BLENDER") if st.get("step", "") == "blender" else tr("AI_STEP_MODEL")
	return tr("AI_TIMEOUT")
