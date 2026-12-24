class_name ScriptPanel
extends PopupPanel
## Roteiro de direção do filme num lugar só: estilo e regras, o que nunca mostrar, o que acontece
## em cada cena e a lista dos comentários dos keyframes. O painel só mostra e avisa; quem guarda
## os textos e monta o roteiro é o editor.

signal text_edited(field: String, index: int, text: String)   # "style" e "never" (índice -1) ou "scene" (índice da cena)
signal jump(film_time: float)                                  # ir até um comentário
signal copy_pressed
signal export_pressed(scope: String)                           # "film" ou "scene"

var style_edit: TextEdit
var never_edit: TextEdit
var scenes_box: VBoxContainer
var notes_box: VBoxContainer
var scene_edits: Array[TextEdit] = []
var caret_bar: CaretBar
var _loading := false


func _init() -> void:
	wrap_controls = true
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	add_child(v)
	var head := HBoxContainer.new()
	var title := Label.new()
	title.text = tr("SCRIPT_TITLE")
	title.add_theme_font_size_override("font_size", 22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close := Button.new()
	close.text = tr("NOTE_DONE")
	close.custom_minimum_size = Vector2(96, 44)
	close.pressed.connect(hide)
	head.add_child(close)
	v.add_child(head)
	var intro := Label.new()
	intro.text = tr("SCRIPT_INTRO")
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.custom_minimum_size = Vector2(700, 0)
	intro.add_theme_color_override("font_color", Color("#9aa5b1"))
	v.add_child(intro)

	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(720, 430)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	sc.add_child(body)
	caret_bar = CaretBar.new(tr("AI_CARET"))
	_caption(body, tr("SCRIPT_STYLE"))
	style_edit = _edit(body, tr("SCRIPT_STYLE_HINT"), 84, "style", -1)
	_caption(body, tr("SCRIPT_NEVER"))
	never_edit = _edit(body, tr("SCRIPT_NEVER_HINT"), 64, "never", -1)
	scenes_box = VBoxContainer.new()
	scenes_box.add_theme_constant_override("separation", 8)
	body.add_child(scenes_box)
	body.add_child(HSeparator.new())
	_caption(body, tr("SCRIPT_NOTES"))
	notes_box = VBoxContainer.new()
	notes_box.add_theme_constant_override("separation", 4)
	body.add_child(notes_box)

	v.add_child(caret_bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	row.add_child(_action("copy", tr("SCRIPT_COPY"), func(): copy_pressed.emit()))
	row.add_child(_action("record", tr("RECORD_PACKAGE"), func(): export_pressed.emit("film"), Icons.RED))


func _action(icon: String, text: String, cb: Callable, color: Color = Icons.DEFAULT_COLOR) -> Button:
	var b := Button.new()
	b.text = text
	b.icon = Icons.tex(icon, color)
	b.add_theme_constant_override("icon_max_width", 22)
	b.custom_minimum_size = Vector2(0, 50)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(cb)
	return b


func _caption(parent: Control, text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 15)
	parent.add_child(l)
	return l


func _edit(parent: Control, hint: String, height: float, field: String, index: int) -> TextEdit:
	var e := TextEdit.new()
	e.placeholder_text = hint
	e.custom_minimum_size = Vector2(0, height)
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	e.text_changed.connect(_on_text.bind(field, index, e))
	caret_bar.watch(e)
	parent.add_child(e)
	return e


func _on_text(field: String, index: int, e: TextEdit) -> void:
	if not _loading:
		text_edited.emit(field, index, e.text)


## model: {style, never, scenes: [{start, end, note}], notes: [{t, who, note}]} (tempos do filme).
func open_with(model: Dictionary) -> void:
	_loading = true
	style_edit.text = String(model.get("style", ""))
	never_edit.text = String(model.get("never", ""))
	for c in scenes_box.get_children():
		c.queue_free()
	scene_edits.clear()
	var scenes: Array = model.get("scenes", [])
	for i in scenes.size():
		_caption(scenes_box, tr("SCRIPT_SCENE") % [i + 1, Direction.timecode(scenes[i].start), Direction.timecode(scenes[i].end)])
		var e := _edit(scenes_box, tr("SCRIPT_SCENE_HINT"), 64, "scene", i)
		e.text = String(scenes[i].get("note", ""))
		scene_edits.append(e)
	for c in notes_box.get_children():
		c.queue_free()
	var notes: Array = model.get("notes", [])
	if notes.is_empty():
		var l := Label.new()
		l.text = tr("SCRIPT_NO_NOTES")
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(680, 0)
		l.add_theme_color_override("font_color", Color("#9aa5b1"))
		notes_box.add_child(l)
	for n in notes:
		var b := Button.new()
		b.text = "%s · %s: %s" % [Direction.timecode(n.t), n.who, n.note]
		b.icon = Icons.tex("note", Icons.BLUE)
		b.add_theme_constant_override("icon_max_width", 20)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.custom_minimum_size = Vector2(0, 44)
		b.pressed.connect(func(): jump.emit(float(n.t)))
		notes_box.add_child(b)
	caret_bar.target = style_edit
	_loading = false
