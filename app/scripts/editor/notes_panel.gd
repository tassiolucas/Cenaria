class_name NotesPanel
extends PopupPanel
## Anotações para a IA sobre um elemento: o comentário do keyframe em que o cursor está, o que o
## elemento é e o que nunca mostrar. O painel só mostra e avisa; quem guarda os textos é o editor.

signal text_edited(field: String, text: String)   # "note", "desc" ou "never"
signal add_ref                                     # anexar uma imagem de referência ao elemento
signal clear_refs
signal make_key                                    # criar um keyframe neste instante para poder comentar

var title_label: Label
var key_title: Label
var key_edit: TextEdit
var no_key_box: VBoxContainer
var no_key_label: Label
var sheet_box: VBoxContainer
var desc_edit: TextEdit
var never_edit: TextEdit
var refs_label: Label
var refs_clear: Button
var caret_bar: CaretBar
var _loading := false


func _init() -> void:
	wrap_controls = true
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	add_child(v)
	var head := HBoxContainer.new()
	title_label = Label.new()
	title_label.add_theme_font_size_override("font_size", 22)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(title_label)
	var close := Button.new()
	close.text = tr("NOTE_DONE")
	close.custom_minimum_size = Vector2(96, 44)
	close.pressed.connect(hide)
	head.add_child(close)
	v.add_child(head)

	key_title = _caption(v, "")
	key_title.add_theme_color_override("font_color", Icons.BLUE)
	key_edit = _edit(v, tr("NOTE_KEY_HINT"), 96, "note")
	no_key_box = VBoxContainer.new()
	no_key_label = Label.new()
	no_key_label.add_theme_color_override("font_color", Color("#9aa5b1"))
	no_key_box.add_child(no_key_label)
	var mk := Button.new()
	mk.text = tr("NOTE_MAKE_KEY")
	mk.icon = Icons.tex("key", Icons.YELLOW)
	mk.add_theme_constant_override("icon_max_width", 22)
	mk.custom_minimum_size = Vector2(0, 48)
	mk.pressed.connect(func(): make_key.emit())
	no_key_box.add_child(mk)
	v.add_child(no_key_box)

	sheet_box = VBoxContainer.new()
	sheet_box.add_theme_constant_override("separation", 8)
	v.add_child(sheet_box)
	sheet_box.add_child(HSeparator.new())
	_caption(sheet_box, tr("NOTE_DESC_TITLE"))
	desc_edit = _edit(sheet_box, tr("NOTE_DESC_HINT"), 96, "desc")
	_caption(sheet_box, tr("NOTE_NEVER_TITLE"))
	never_edit = _edit(sheet_box, tr("NOTE_NEVER_HINT"), 70, "never")

	var refs := HBoxContainer.new()
	refs.add_theme_constant_override("separation", 8)
	sheet_box.add_child(refs)
	var add := Button.new()
	add.text = tr("REF_ADD")
	add.custom_minimum_size = Vector2(0, 48)
	add.pressed.connect(func(): add_ref.emit())
	refs.add_child(add)
	refs_label = Label.new()
	refs_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	refs.add_child(refs_label)
	refs_clear = Button.new()
	refs_clear.text = tr("REF_CLEAR")
	refs_clear.custom_minimum_size = Vector2(0, 48)
	refs_clear.pressed.connect(func(): clear_refs.emit())
	refs.add_child(refs_clear)

	caret_bar = CaretBar.new(tr("AI_CARET"))
	for e in [key_edit, desc_edit, never_edit]:
		caret_bar.watch(e)
	v.add_child(caret_bar)


func _caption(parent: Control, text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 15)
	parent.add_child(l)
	return l


func _edit(parent: Control, hint: String, height: float, field: String) -> TextEdit:
	var e := TextEdit.new()
	e.placeholder_text = hint
	e.custom_minimum_size = Vector2(620, height)
	e.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	e.text_changed.connect(_on_text.bind(field, e))
	parent.add_child(e)
	return e


func _on_text(field: String, e: TextEdit) -> void:
	if not _loading:
		text_edited.emit(field, e.text)


## Mostra as anotações de um elemento num instante. `sheet` = false esconde a ficha (câmeras e luzes).
func open_for(el_title: String, time_text: String, has_key: bool, note: String, desc: String, never: String, sheet := true) -> void:
	_loading = true
	title_label.text = "%s · %s" % [tr("NOTES_TITLE"), el_title]
	key_title.text = tr("NOTE_KEY_TITLE") % time_text
	key_edit.visible = has_key
	key_edit.text = note
	no_key_box.visible = not has_key
	no_key_label.text = tr("NOTE_NO_KEY") % [el_title, time_text]
	sheet_box.visible = sheet
	desc_edit.text = desc
	never_edit.text = never
	caret_bar.target = key_edit if has_key else desc_edit
	_loading = false


func set_refs(count: int) -> void:
	refs_label.text = tr("REF_COUNT") % count if count > 0 else tr("REF_NONE")
	refs_clear.visible = count > 0


## Põe o cursor no campo certo depois de abrir: no comentário, se houver keyframe; senão na descrição.
func focus_first() -> void:
	var e: TextEdit = key_edit if key_edit.visible else desc_edit
	if e.is_visible_in_tree():
		e.grab_focus()
		e.set_caret_line(e.get_line_count() - 1)
		e.set_caret_column(e.get_line(e.get_line_count() - 1).length())
