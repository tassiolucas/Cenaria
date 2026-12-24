extends Control
## Editor do Cenaria: cena (lista de elementos), viewport 3D, inspetor e linha do tempo.
## Gestos no viewport: 1 dedo gira a vista (ou move o objeto selecionado), 2 dedos arrastam e
## aproximam, toque rápido seleciona. Na vista da câmera, os gestos pilotam a câmera.
## Linha de comando: `-- --record-test` grava a cena de demonstração; `-- --shot arquivo.png` tira um print.

const SAVE_PATH := "user://projects/atual.json"
const ACCENT := Color("#e07a5f")
const MODES := ["move", "rotate", "scale"]
const AXES := [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
const AXIS_COLORS := [Color("#ff5d5d"), Color("#6fdc6f"), Color("#5da2ff")]
const TL_LABEL_W := 170.0
const TL_RULER_H := 26.0
const TL_ROW_H := 30.0
const TL_ROWS := 4
const LENSES := [18, 24, 35, 50, 85, 135]
const ASPECTS := ["16:9", "2.39:1", "1.85:1", "4:3", "1:1", "9:16"]

var world: SceneWorld
var sub_viewport: SubViewport
var vp_container: SubViewportContainer
var aspect_box: AspectRatioContainer
var touch_layer: Control
var editor_camera: Camera3D
var orbit := OrbitCam.new()
var pilot := OrbitCam.new()
var recorder: Recorder

var selected_id := ""
var mode := "move"
var view_camera := false
var aspect := "16:9"
var time := 0.0
var playing := false

# widgets
var outliner: ItemList
var inspector: VBoxContainer
var mode_buttons := {}
var view_button: Button
var record_button: Button
var status_label: Label
var hint_label: Label
var take_select: OptionButton
var play_button: Button
var tracks_view: Control
var seq_view: Control
var overlay: Control
var auto_key := true
var ai_panel: AiPanel
var active_axis := -1
var tl_dragging := false
var tl_key := {}
var sel_clip := -1
var seq_playing := false
var seq_t := 0.0
var time_label: Label
var duration_spin: SpinBox
var camera_here_button: Button
var save_timer: Timer
var _updating_ui := false

# gestos
var touches := {}
var gesture := ""          # "", "orbit", "object", "two"
var touch_start := Vector2.ZERO
var touch_start_ms := 0
var moved := false
var drag_plane_y := 0.0
var drag_last_hit = null
var two_last_center := Vector2.ZERO
var two_last_dist := 0.0


func _ready() -> void:
	var cli := OS.get_cmdline_user_args()
	var lang := cli.find("--lang")
	if lang >= 0 and lang + 1 < cli.size():
		TranslationServer.set_locale(cli[lang + 1])
	theme = _make_theme()
	_build_layout()
	recorder = Recorder.new()
	add_child(recorder)
	recorder.progress.connect(func(f, total): status_label.text = "%s %d/%d" % [tr("RECORDING"), f, total])
	recorder.finished.connect(_on_recorded)
	save_timer = Timer.new()
	save_timer.one_shot = true
	save_timer.wait_time = 1.0
	save_timer.timeout.connect(func(): DirAccess.make_dir_recursive_absolute(SAVE_PATH.get_base_dir()); Project.save_to(SAVE_PATH))
	add_child(save_timer)

	var args := OS.get_cmdline_user_args()
	if "--record-test" in args or "--shot" in args or Project.load_from(SAVE_PATH) != "":
		load_demo()
	_rebuild_all()
	if "--record-test" in args:
		_start_recording.call_deferred()
	var shot := args.find("--shot")
	if shot >= 0 and shot + 1 < args.size():
		_take_shot.call_deferred(args[shot + 1], args.slice(shot + 2))


# ---------------------------------------------------------------- tema e layout

func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 17
	for type in ["Button", "MenuButton", "OptionButton", "CheckButton"]:
		t.set_constant("icon_max_width", type, 22)
		t.set_constant("h_separation", type, 8)
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("#16181d")
	panel.set_content_margin_all(10)
	t.set_stylebox("panel", "PanelContainer", panel)
	var pop := StyleBoxFlat.new()
	pop.bg_color = Color("#1d2027")
	pop.set_corner_radius_all(12)
	pop.set_content_margin_all(16)
	pop.border_color = Color(1, 1, 1, 0.12)
	pop.set_border_width_all(1)
	t.set_stylebox("panel", "PopupPanel", pop)
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = {"normal": Color("#2a2e36"), "hover": Color("#343a44"), "pressed": ACCENT,
			"disabled": Color("#202329"), "focus": Color("#2a2e36")}[state]
		sb.set_corner_radius_all(8)
		sb.set_content_margin_all(8)
		sb.content_margin_left = 12
		sb.content_margin_right = 12
		if state == "focus":
			sb.draw_center = false
			sb.border_color = Color(1, 1, 1, 0.15)
			sb.set_border_width_all(1)
		t.set_stylebox(state, "Button", sb)
		t.set_stylebox(state, "MenuButton", sb)
		t.set_stylebox(state, "OptionButton", sb)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	var field := StyleBoxFlat.new()
	field.bg_color = Color("#22252c")
	field.set_corner_radius_all(6)
	field.set_content_margin_all(6)
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("normal", "ItemList", field)
	t.set_stylebox("panel", "ItemList", field)
	var sel := StyleBoxFlat.new()
	sel.bg_color = ACCENT.darkened(0.25)
	sel.set_corner_radius_all(6)
	t.set_stylebox("selected", "ItemList", sel)
	t.set_stylebox("selected_focus", "ItemList", sel)
	t.set_constant("v_separation", "ItemList", 10)
	t.set_color("font_color", "Label", Color("#d7dbe0"))
	var track := StyleBoxFlat.new()
	track.bg_color = Color("#2a2e36")
	track.set_corner_radius_all(4)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	t.set_stylebox("slider", "HSlider", track)
	var filled := track.duplicate()
	filled.bg_color = ACCENT.darkened(0.3)
	t.set_stylebox("grabber_area", "HSlider", filled)
	t.set_stylebox("grabber_area_highlight", "HSlider", filled)
	return t


func _build_layout() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)
	root.add_child(_build_top_bar())
	var middle := HBoxContainer.new()
	middle.size_flags_vertical = Control.SIZE_EXPAND_FILL
	middle.add_theme_constant_override("separation", 0)
	root.add_child(middle)
	middle.add_child(_build_outliner())
	middle.add_child(_build_viewport())
	middle.add_child(_build_inspector_panel())
	root.add_child(_build_timeline())


func _btn(text: String, cb: Callable, toggle := false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(48, 48)
	b.toggle_mode = toggle
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	return b


## Botão com ícone vetorial (e texto opcional).
func _ibtn(icon: String, text: String, cb: Callable, toggle := false, color: Color = Icons.DEFAULT_COLOR) -> Button:
	var b := _btn(text, cb, toggle)
	b.icon = Icons.tex(icon, color)
	if text == "":
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return b


func _spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


func _build_top_bar() -> Control:
	var p := PanelContainer.new()
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	p.add_child(h)
	var menu := MenuButton.new()
	menu.text = tr("APP_NAME")
	menu.icon = Icons.tex("menu")
	menu.custom_minimum_size = Vector2(48, 48)
	menu.flat = false
	var pm := menu.get_popup()
	pm.add_item(tr("MENU_NEW_PROJECT"), 0)
	pm.add_item(tr("MENU_DEMO"), 1)
	pm.add_separator()
	pm.add_item(tr("MENU_SAVE"), 2)
	pm.id_pressed.connect(_on_main_menu)
	h.add_child(menu)
	h.add_child(_spacer())
	var group := ButtonGroup.new()
	for m in MODES:
		var b := _btn(tr("MODE_" + m.to_upper()), func(): _set_mode(m), true)
		b.button_group = group
		b.button_pressed = m == mode
		mode_buttons[m] = b
		h.add_child(b)
	h.add_child(_spacer())
	view_button = _ibtn("camera", tr("VIEW_CAMERA"), _toggle_view, true)
	h.add_child(view_button)
	var asp := OptionButton.new()
	asp.custom_minimum_size = Vector2(110, 48)
	asp.focus_mode = Control.FOCUS_NONE
	for a in ASPECTS:
		asp.add_item(a)
	asp.item_selected.connect(func(i): aspect = ASPECTS[i]; _apply_view())
	h.add_child(asp)
	record_button = _ibtn("record", tr("RECORD"), _start_recording, false, Icons.RED)
	record_button.add_theme_color_override("font_color", Color("#ff6b6b"))
	h.add_child(record_button)
	return p


func _build_outliner() -> Control:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(250, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	var head := HBoxContainer.new()
	var title := Label.new()
	title.text = tr("SCENE")
	title.add_theme_font_size_override("font_size", 20)
	head.add_child(title)
	head.add_child(_spacer())
	var add := MenuButton.new()
	add.text = tr("ADD")
	add.icon = Icons.tex("plus")
	add.flat = false
	add.custom_minimum_size = Vector2(48, 48)
	var pm := add.get_popup()
	pm.add_theme_font_size_override("font_size", 19)
	var items := [["ADD_BOX", "box"], ["ADD_SPHERE", "sphere"], ["ADD_CYLINDER", "cylinder"], ["ADD_WALL", "plane"],
		["ADD_CHARACTER", "character"], ["-", ""], ["MENU_ADD_CAMERA", "camera"], ["ADD_CAMERA_HERE", "camera_here"],
		["-", ""], ["ADD_SPOT", "spot"], ["ADD_POINT", "point"], ["ADD_SUN", "sun"], ["-", ""], ["ADD_AI", "ai"], ["MENU_IMPORT", "import"]]
	for i in items.size():
		if items[i][0] == "-":
			pm.add_separator()
		else:
			pm.add_item(tr(items[i][0]), i)
			if items[i][1] == "ai":
				pm.set_item_icon(pm.get_item_index(i), Icons.tex("sparkle", Icons.YELLOW))
				pm.set_item_icon_max_width(pm.get_item_index(i), 22)
	pm.id_pressed.connect(func(id): _add(items[id][1]))
	head.add_child(add)
	v.add_child(head)
	outliner = ItemList.new()
	outliner.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outliner.add_theme_font_size_override("font_size", 18)
	outliner.fixed_icon_size = Vector2i(24, 24)
	outliner.add_theme_constant_override("icon_margin", 8)
	outliner.item_selected.connect(func(i): _select(outliner.get_item_metadata(i)))
	v.add_child(outliner)
	var row := HBoxContainer.new()
	var dup := _btn(tr("DUPLICATE"), _duplicate_selected)
	dup.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(dup)
	var del := _btn(tr("DELETE"), _delete_selected)
	row.add_child(del)
	v.add_child(row)
	return p


func _build_viewport() -> Control:
	var area := Control.new()
	area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	area.clip_contents = true
	var bg := ColorRect.new()
	bg.color = Color("#0d0e11")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	area.add_child(bg)
	aspect_box = AspectRatioContainer.new()
	aspect_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	aspect_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	area.add_child(aspect_box)
	vp_container = SubViewportContainer.new()
	vp_container.stretch = true
	vp_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	aspect_box.add_child(vp_container)
	sub_viewport = SubViewport.new()
	sub_viewport.msaa_3d = Viewport.MSAA_2X
	sub_viewport.size = Vector2i(1280, 720)
	vp_container.add_child(sub_viewport)
	world = SceneWorld.new()
	sub_viewport.add_child(world)
	editor_camera = Camera3D.new()
	editor_camera.fov = 55
	editor_camera.far = 200
	world.add_child(editor_camera)
	editor_camera.current = true

	overlay = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.draw.connect(_draw_overlay)
	area.add_child(overlay)
	touch_layer = Control.new()
	touch_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	touch_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	touch_layer.gui_input.connect(_on_viewport_input)
	area.add_child(touch_layer)
	area.resized.connect(_apply_view)

	hint_label = Label.new()
	hint_label.position = Vector2(14, 10)
	hint_label.add_theme_font_size_override("font_size", 15)
	hint_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.55))
	hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	area.add_child(hint_label)
	status_label = Label.new()
	status_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	status_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	status_label.offset_left = 14
	status_label.offset_bottom = -16
	status_label.offset_top = -16
	status_label.add_theme_font_size_override("font_size", 16)
	status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	area.add_child(status_label)
	camera_here_button = _ibtn("pin", tr("CAMERA_HERE"), _camera_here)
	camera_here_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	camera_here_button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	camera_here_button.grow_vertical = Control.GROW_DIRECTION_BEGIN
	camera_here_button.offset_left = -14
	camera_here_button.offset_right = -14
	camera_here_button.offset_top = -14
	camera_here_button.offset_bottom = -14
	area.add_child(camera_here_button)
	return area


func _build_inspector_panel() -> Control:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(290, 0)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	p.add_child(sc)
	inspector = VBoxContainer.new()
	inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector.add_theme_constant_override("separation", 8)
	sc.add_child(inspector)
	return p


func _build_timeline() -> Control:
	var p := PanelContainer.new()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	take_select = OptionButton.new()
	take_select.custom_minimum_size = Vector2(110, 48)
	take_select.focus_mode = Control.FOCUS_NONE
	take_select.item_selected.connect(func(i): Project.select_take(take_select.get_item_metadata(i)); _rebuild_all())
	row.add_child(take_select)
	row.add_child(_btn(tr("TAKE_DUPLICATE"), func(): Project.duplicate_take(Project.current_take_id); _rebuild_all(); _changed()))
	play_button = _ibtn("play", "", _toggle_play)
	play_button.custom_minimum_size = Vector2(64, 48)
	row.add_child(play_button)
	time_label = Label.new()
	time_label.custom_minimum_size = Vector2(110, 0)
	time_label.add_theme_font_size_override("font_size", 18)
	row.add_child(time_label)
	row.add_child(_ibtn("prev_key", "", func(): _jump_key(-1)))
	var addk := _ibtn("key", tr("KEY_ADD"), _add_key, false, Icons.YELLOW)
	addk.add_theme_color_override("font_color", Color("#ffd166"))
	row.add_child(addk)
	row.add_child(_ibtn("next_key", "", func(): _jump_key(1)))
	row.add_child(_ibtn("close", tr("KEY_REMOVE"), _remove_key))
	var auto := CheckButton.new()
	auto.text = tr("AUTO_KEY")
	auto.button_pressed = auto_key
	auto.focus_mode = Control.FOCUS_NONE
	auto.toggled.connect(func(on): auto_key = on)
	row.add_child(auto)
	row.add_child(_spacer())
	var dl := Label.new()
	dl.text = tr("DURATION")
	row.add_child(dl)
	duration_spin = SpinBox.new()
	duration_spin.min_value = 0.5
	duration_spin.max_value = 120
	duration_spin.step = 0.5
	duration_spin.suffix = "s"
	duration_spin.custom_minimum_size = Vector2(110, 48)
	duration_spin.value_changed.connect(_on_duration)
	row.add_child(duration_spin)

	tracks_view = Control.new()
	tracks_view.custom_minimum_size = Vector2(0, TL_RULER_H + TL_ROWS * TL_ROW_H)
	tracks_view.clip_contents = true
	tracks_view.draw.connect(_draw_tracks)
	tracks_view.gui_input.connect(_on_tracks_input)
	v.add_child(tracks_view)

	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 8)
	v.add_child(srow)
	var sl := Label.new()
	sl.text = tr("SEQUENCE")
	sl.custom_minimum_size = Vector2(TL_LABEL_W - 8, 0)
	srow.add_child(sl)
	seq_view = Control.new()
	seq_view.custom_minimum_size = Vector2(0, 44)
	seq_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seq_view.clip_contents = true
	seq_view.draw.connect(_draw_seq)
	seq_view.gui_input.connect(_on_seq_input)
	srow.add_child(seq_view)
	var brow := HBoxContainer.new()
	brow.add_theme_constant_override("separation", 8)
	v.add_child(brow)
	brow.add_child(_ibtn("plus", tr("SEQ_ADD"), _seq_add))
	brow.add_child(_btn(tr("SEQ_SPLIT"), _seq_split))
	brow.add_child(_ibtn("arrow_left", "", func(): _seq_move(-1)))
	brow.add_child(_ibtn("arrow_right", "", func(): _seq_move(1)))
	brow.add_child(_btn(tr("SEQ_REMOVE"), _seq_remove))
	brow.add_child(_spacer())
	brow.add_child(_ibtn("play", tr("SEQ_PLAY"), _seq_toggle_play))
	var exp := _ibtn("record", tr("SEQ_EXPORT"), _seq_export, false, Icons.RED)
	exp.add_theme_color_override("font_color", Color("#ff6b6b"))
	brow.add_child(exp)
	return p


# ---------------------------------------------------------------- projeto

func load_demo() -> void:
	Project.new_project(tr("DEMO_PROJECT"))
	var take := Project.current_take()
	take.duration = 4.0
	Project.add_element({"kind": "character", "title": "Ana", "color": "#e07a5f", "pos": [0, 0, 0], "rot": [0, 160, 0], "scale": [1, 1, 1]})
	Project.add_element({"kind": "object", "shape": "box", "title": tr("DEMO_TABLE"), "color": "#81b29a", "pos": [0.9, 0, 0], "rot": [0, 0, 0], "scale": [1.2, 0.75, 0.8]})
	Project.add_element({"kind": "object", "shape": "plane", "title": tr("DEMO_WALL"), "color": "#4a5160", "pos": [0, 0, -2.5], "rot": [0, 0, 0], "scale": [3, 1.4, 1]})
	var light := Project.add_element({"kind": "light", "title": tr("DEMO_KEY_LIGHT"), "color": "#fff1d6", "props": {"type": "spot", "energy": 2.5, "range": 12.0, "angle": 40.0}})
	_look(light, Vector3(2.5, 3.2, 2.5), Vector3(0, 1, 0))
	var fill := Project.add_element({"kind": "light", "title": tr("DEMO_FILL_LIGHT"), "color": "#9ec5ff", "props": {"type": "point", "energy": 0.8, "range": 8.0}})
	fill.pos = [-3, 2, 1]
	var cam := Project.add_element({"kind": "camera", "title": tr("CAMERA") + " A", "props": {"lens": 35.0}})
	_look(cam, Vector3(-3, 1.6, 3.2), Vector3(0, 1.4, 0))
	take.activeCameraId = cam.id
	var keys := Project.keys_for(cam.id, true)
	cam.props.lens = 24.0
	Anim.set_key(keys, {"t": 0.0, "pos": cam.pos, "rot": cam.rot, "lens": 24.0})
	var end := cam.duplicate(true)
	_look(end, Vector3(1.8, 1.5, 3.0), Vector3(0, 1.4, 0))
	Anim.set_key(keys, {"t": 4.0, "pos": end.pos, "rot": end.rot, "lens": 35.0})
	selected_id = ""
	time = 0.0


func _look(el: Dictionary, from: Vector3, to: Vector3) -> void:
	var t := Transform3D(Basis.looking_at(to - from, Vector3.UP), from)
	el.pos = Anim.arr(from)
	el.rot = Anim.arr(t.basis.get_euler() * 180.0 / PI)
	el.scale = [1, 1, 1]


func _changed() -> void:
	save_timer.start()


func _on_main_menu(id: int) -> void:
	match id:
		0:
			Project.new_project(tr("UNTITLED"))
			Project.current_take().duration = 5.0
			var cam := Project.add_element({"kind": "camera", "title": tr("CAMERA") + " A", "props": {"lens": 35.0}})
			_look(cam, Vector3(0, 1.6, 5), Vector3(0, 1, 0))
			Project.current_take().activeCameraId = cam.id
			selected_id = ""
		1:
			load_demo()
		2:
			DirAccess.make_dir_recursive_absolute(SAVE_PATH.get_base_dir())
			status_label.text = tr("SAVED") if Project.save_to(SAVE_PATH) == OK else tr("SAVE_FAILED")
	time = 0.0
	_rebuild_all()
	_changed()


func _rebuild_all() -> void:
	world.build(Project.current_take())
	if Project.find_element(selected_id).is_empty():
		selected_id = ""
	time = clamp(time, 0.0, Project.current_take().duration)
	_refresh_outliner()
	_refresh_takes()
	_refresh_timeline()
	_apply_view()
	_apply_time()
	_refresh_inspector()


# ---------------------------------------------------------------- lista da cena

const KIND_ICON := {"camera": "camera", "light": "light", "character": "person", "object": "box"}


func _refresh_outliner() -> void:
	outliner.clear()
	var active: Dictionary = Project.active_camera()
	for el in Project.current_take().elements:
		# câmera que grava fica vermelha; losango amarelo no canto = elemento animado
		var recording_cam: bool = el.kind == "camera" and el.id == active.get("id", "")
		var animated: bool = not Project.keys_for(el.id).is_empty()
		var icon := Icons.tex(KIND_ICON.get(el.kind, "box"), Icons.RED if recording_cam else Icons.DEFAULT_COLOR, animated)
		var i := outliner.add_item(el.get("title", "?"), icon)
		outliner.set_item_metadata(i, el.id)
		if el.id == selected_id:
			outliner.select(i)


func _select(id: String) -> void:
	selected_id = id
	world.show_selection(id)
	for i in outliner.item_count:
		if outliner.get_item_metadata(i) == id:
			outliner.select(i)
	if id == "":
		outliner.deselect_all()
	_refresh_inspector()
	_refresh_timeline()


func _add(what: String) -> void:
	var el := {}
	var front := orbit.pivot
	front.y = 0
	match what:
		"box", "sphere", "cylinder", "plane":
			var names := {"box": "ADD_BOX", "sphere": "ADD_SPHERE", "cylinder": "ADD_CYLINDER", "plane": "ADD_WALL"}
			el = {"kind": "object", "shape": what, "title": tr(names[what]), "color": "#9aa5b1"}
			el.pos = Anim.arr(front)
		"character":
			el = {"kind": "character", "title": tr("CHARACTER") + " %d" % (_count("character") + 1), "color": "#e07a5f", "pos": Anim.arr(front)}
		"camera", "camera_here":
			el = {"kind": "camera", "title": tr("CAMERA") + " " + char(65 + _count("camera")), "props": {"lens": 35.0}}
			if what == "camera_here":
				var t := editor_camera.global_transform
				el.pos = Anim.arr(t.origin)
				el.rot = Anim.arr(t.basis.get_euler() * 180.0 / PI)
			else:
				_look(el, front + Vector3(0, 1.6, 4), front + Vector3(0, 1.2, 0))
		"spot", "point", "sun":
			var names := {"spot": "ADD_SPOT", "point": "ADD_POINT", "sun": "ADD_SUN"}
			el = {"kind": "light", "title": tr(names[what]), "color": "#ffffff", "props": {"type": what, "energy": 1.5 if what == "sun" else 3.0, "range": 10.0, "angle": 35.0}}
			_look(el, front + Vector3(2, 3, 2), front + Vector3(0, 1, 0))
		"import":
			_open_import()
			return
		"ai":
			_open_ai()
			return
	el.merge({"rot": [0, 0, 0], "scale": [1, 1, 1], "pos": [0, 0, 0]})
	Project.add_element(el)
	if el.kind == "camera" and Project.cameras().size() == 1:
		Project.current_take().activeCameraId = el.id
	_rebuild_all()
	_select(el.id)
	_changed()


func _count(kind: String) -> int:
	return Project.current_take().elements.filter(func(e): return e.kind == kind).size()


func _duplicate_selected() -> void:
	var el := Project.find_element(selected_id)
	if el.is_empty():
		return
	var copy: Dictionary = el.duplicate(true)
	copy.erase("id")
	copy.title = el.title + " 2"
	var p := Anim.v3(copy.pos) + Vector3(0.6, 0, 0.6)
	copy.pos = Anim.arr(p)
	Project.add_element(copy)
	_rebuild_all()
	_select(copy.id)
	_changed()


func _delete_selected() -> void:
	if selected_id == "":
		return
	Project.remove_element(selected_id)
	selected_id = ""
	_rebuild_all()
	_changed()


# ---------------------------------------------------------------- importar .glb

func _open_import() -> void:
	var filters := PackedStringArray(["*.glb, *.gltf ; glTF"])
	if DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		DisplayServer.file_dialog_show(tr("MENU_IMPORT"), "", "", false, DisplayServer.FILE_DIALOG_MODE_OPEN_FILE, filters,
			func(ok: bool, paths: PackedStringArray, _f: int): if ok and not paths.is_empty(): _import_file(paths[0]))
		return
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.filters = filters
	fd.size = Vector2i(900, 650)
	fd.file_selected.connect(func(p): _import_file(p); fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	add_child(fd)
	fd.popup_centered()


func _open_ai() -> void:
	if ai_panel == null:
		ai_panel = AiPanel.new()
		ai_panel.theme = theme
		add_child(ai_panel)
		ai_panel.model_ready.connect(func(path): ai_panel.hide(); _import_file(path))
	# no alto da tela, para o teclado do iPad não cobrir os campos
	ai_panel.popup(Rect2i(int(size.x * 0.5) - 330, 24, 660, 0))


func _import_file(path: String) -> void:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		status_label.text = tr("IMPORT_FAILED") + ": " + path.get_file()
		return
	DirAccess.make_dir_recursive_absolute("user://assets")
	var dest := "user://assets/%s.%s" % [Project.uid(), path.get_extension().to_lower()]
	var f := FileAccess.open(dest, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
	var r := GltfLoader.load_file(ProjectSettings.globalize_path(dest))
	if r.error != "":
		status_label.text = r.error
		return
	var root: Node3D = r.root
	var count := 0
	# cada objeto de primeiro nível do Blender vira um elemento, com o nome que tinha lá
	for child in root.get_children():
		if not child is Node3D:
			continue
		var c: Node3D = child
		Project.add_element({"kind": "object", "shape": "glb", "title": String(c.name), "color": "#9aa5b1",
			"pos": Anim.arr(c.position), "rot": Anim.arr(c.rotation_degrees), "scale": Anim.arr(c.scale),
			"props": {"path": dest, "node": String(c.name)}})
		count += 1
	root.free()
	status_label.text = tr("IMPORTED") % [count, path.get_file()]
	_rebuild_all()
	_changed()


# ---------------------------------------------------------------- inspetor

func _refresh_inspector() -> void:
	_updating_ui = true
	for c in inspector.get_children():
		c.queue_free()
	var el := Project.find_element(selected_id)
	if el.is_empty():
		var l := Label.new()
		l.text = tr("INSPECTOR_EMPTY")
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.add_theme_color_override("font_color", Color(1, 1, 1, 0.5))
		inspector.add_child(l)
		_updating_ui = false
		return
	var v := _values(el)
	var name_edit := LineEdit.new()
	name_edit.text = el.get("title", "")
	name_edit.custom_minimum_size = Vector2(0, 44)
	name_edit.add_theme_font_size_override("font_size", 19)
	name_edit.text_submitted.connect(func(s): el.title = s; _refresh_outliner(); _changed())
	name_edit.focus_exited.connect(func(): el.title = name_edit.text; _refresh_outliner(); _changed())
	inspector.add_child(name_edit)
	if not Project.keys_for(el.id).is_empty():
		var note := Label.new()
		note.text = tr("ANIMATED_NOTE")
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.add_theme_font_size_override("font_size", 14)
		note.add_theme_color_override("font_color", Color("#ffd166"))
		inspector.add_child(note)

	_section(tr("POSITION"))
	_vec_row(v.pos, 0.05, func(vec): _commit(el, {"pos": vec}))
	_section(tr("ROTATION"))
	_vec_row(v.rot, 1.0, func(vec): _commit(el, {"rot": vec}))
	if el.kind == "object" or el.kind == "character":
		_section(tr("SIZE"))
		_vec_row(v.scale, 0.05, func(vec): _commit(el, {"scale": vec}))
	if el.kind != "camera":
		_section(tr("COLOR"))
		var cp := ColorPickerButton.new()
		cp.color = Color(el.get("color", "#ffffff"))
		cp.custom_minimum_size = Vector2(0, 44)
		cp.color_changed.connect(func(c): el.color = "#" + c.to_html(false); world.build(Project.current_take()); _apply_time(); world.show_selection(selected_id); _changed())
		inspector.add_child(cp)
	if el.kind == "camera":
		_camera_fields(el, v)
	elif el.kind == "light":
		_light_fields(el)


func _section(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", Color(1, 1, 1, 0.5))
	inspector.add_child(l)


func _spin(value: float, step: float, cb: Callable, min_v := -1000.0, max_v := 1000.0) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(0, 44)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.select_all_on_focus = true
	s.value_changed.connect(func(val): _spin_changed(cb, val))
	return s


func _spin_changed(cb: Callable, val: float) -> void:
	if not _updating_ui:
		cb.call(val)


func _vec_row(vec: Vector3, step: float, cb: Callable) -> void:
	var h := HBoxContainer.new()
	var spins := []
	for i in 3:
		var s := _spin(vec[i], step, func(_val): cb.call(Vector3(spins[0].value, spins[1].value, spins[2].value)))
		s.prefix = ["X", "Y", "Z"][i]
		spins.append(s)
		h.add_child(s)
	inspector.add_child(h)


func _camera_fields(el: Dictionary, v: Dictionary) -> void:
	_section(tr("LENS"))
	var h := HBoxContainer.new()
	var lens_spin := _spin(v.lens, 1.0, func(val): _commit(el, {"lens": val}), 8.0, 300.0)
	lens_spin.suffix = "mm"
	var presets := MenuButton.new()
	presets.text = tr("PRESETS")
	presets.icon = Icons.tex("chevron")
	presets.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	presets.flat = false
	presets.custom_minimum_size = Vector2(96, 44)
	for l in LENSES:
		presets.get_popup().add_item("%d mm" % l)
	presets.get_popup().add_theme_font_size_override("font_size", 19)
	presets.get_popup().index_pressed.connect(func(i): _commit(el, {"lens": float(LENSES[i])}))
	h.add_child(lens_spin)
	h.add_child(presets)
	inspector.add_child(h)
	var active: bool = Project.active_camera().get("id", "") == el.id
	var use := CheckButton.new()
	use.text = tr("CAMERA_RECORDS")
	use.button_pressed = active
	use.disabled = active
	use.toggled.connect(func(_on): _make_active(el))
	inspector.add_child(use)
	inspector.add_child(_btn(tr("LOOK_THROUGH"), func(): _make_active(el); view_camera = true; _apply_view()))
	inspector.add_child(_ibtn("pin", tr("CAMERA_HERE"), _camera_here))


func _make_active(el: Dictionary) -> void:
	Project.current_take().activeCameraId = el.id
	_refresh_outliner()
	_refresh_inspector()
	_apply_view()
	_changed()


func _light_fields(el: Dictionary) -> void:
	var props: Dictionary = el.get("props", {})
	el.props = props
	_section(tr("LIGHT_TYPE"))
	var types := ["spot", "point", "sun"]
	var ob := OptionButton.new()
	ob.custom_minimum_size = Vector2(0, 44)
	ob.focus_mode = Control.FOCUS_NONE
	for t in types:
		ob.add_item(tr({"spot": "ADD_SPOT", "point": "ADD_POINT", "sun": "ADD_SUN"}[t]))
	ob.select(types.find(props.get("type", "spot")))
	ob.item_selected.connect(func(i): props.type = types[i]; world.build(Project.current_take()); _apply_time(); world.show_selection(selected_id); _refresh_inspector(); _changed())
	inspector.add_child(ob)
	_section(tr("INTENSITY"))
	inspector.add_child(_spin(float(props.get("energy", 2.0)), 0.1, func(val): props.energy = val; _apply_time(); _changed(), 0.0, 50.0))
	if props.get("type", "spot") != "sun":
		_section(tr("RANGE"))
		inspector.add_child(_spin(float(props.get("range", 10.0)), 0.5, func(val): props.range = val; _apply_time(); _changed(), 0.5, 100.0))
	if props.get("type", "spot") == "spot":
		_section(tr("ANGLE"))
		inspector.add_child(_spin(float(props.get("angle", 35.0)), 1.0, func(val): props.angle = val; _apply_time(); _changed(), 1.0, 89.0))


# ---------------------------------------------------------------- valores e keyframes

func _values(el: Dictionary) -> Dictionary:
	return Anim.sample(el, Project.keys_for(el.id), time)


## Grava uma mudança: se o elemento tem keyframes, cria/atualiza a chave no tempo atual (auto-key);
## senão, muda a posição base do elemento.
func _commit(el: Dictionary, change: Dictionary, refresh_inspector := true) -> void:
	var v := _values(el)
	v.merge(change, true)
	var keys := Project.keys_for(el.id)
	if keys.is_empty() and not (auto_key and time > 0.02):
		el.pos = Anim.arr(v.pos)
		el.rot = Anim.arr(v.rot)
		el.scale = Anim.arr(v.scale)
		if el.kind == "camera":
			el.props = el.get("props", {})
			el.props.lens = v.lens
	else:
		if keys.is_empty():
			# primeira mudança fora do início: guarda onde estava em 0 s e anima até aqui
			keys = Project.keys_for(el.id, true)
			Anim.set_key(keys, _key_from(el, Anim.sample(el, [], 0.0), 0.0))
			status_label.text = tr("AUTO_KEY_CREATED") % [el.get("title", ""), time]
			_refresh_outliner()
		Anim.set_key(keys, _key_from(el, v))
		tracks_view.queue_redraw()
	_apply_time()
	if refresh_inspector:
		_refresh_inspector()
	_changed()


func _key_from(el: Dictionary, v: Dictionary, t := -1.0) -> Dictionary:
	var k := {"t": snappedf(time if t < 0.0 else t, 0.01), "pos": Anim.arr(v.pos), "rot": Anim.arr(v.rot), "scale": Anim.arr(v.scale)}
	if el.kind == "camera":
		k.lens = v.lens
	return k


func _key_target() -> Dictionary:
	var el := Project.find_element(selected_id)
	return el if not el.is_empty() else Project.active_camera()


func _add_key() -> void:
	var el := _key_target()
	if el.is_empty():
		return
	var keys := Project.keys_for(el.id, true)
	Anim.set_key(keys, _key_from(el, _values(el)))
	_refresh_outliner()
	_refresh_timeline()
	_refresh_inspector()
	_changed()


func _remove_key() -> void:
	var el := _key_target()
	if el.is_empty():
		return
	var keys := Project.keys_for(el.id)
	var before := _values(el)
	if Anim.remove_key(keys, time) and keys.is_empty():
		# sem chaves, o elemento fica parado onde estava
		el.pos = Anim.arr(before.pos)
		el.rot = Anim.arr(before.rot)
		el.scale = Anim.arr(before.scale)
	_apply_time()
	_refresh_outliner()
	_refresh_timeline()
	_refresh_inspector()
	_changed()


func _jump_key(dir: int) -> void:
	var el := _key_target()
	if el.is_empty():
		return
	var keys := Project.keys_for(el.id)
	var target := -1.0
	for k in keys:
		var t := float(k.t)
		if dir > 0 and t > time + Anim.SAME_TIME and (target < 0 or t < target):
			target = t
		elif dir < 0 and t < time - Anim.SAME_TIME and (target < 0 or t > target):
			target = t
	if target >= 0:
		_set_time(target)


# ---------------------------------------------------------------- tempo e takes

func _refresh_takes() -> void:
	take_select.clear()
	var scene := Project.current_scene()
	for t in scene.get("takes", []):
		take_select.add_item("Take %d" % int(t.number))
		take_select.set_item_metadata(take_select.item_count - 1, t.id)
		if t.id == Project.current_take_id:
			take_select.select(take_select.item_count - 1)


func _refresh_timeline() -> void:
	_updating_ui = true
	var dur: float = Project.current_take().duration
	duration_spin.value = dur
	time_label.text = "%.2f / %.1fs" % [time, dur]
	_updating_ui = false
	tracks_view.queue_redraw()
	seq_view.queue_redraw()


# ---------------------------------------------------------------- trilhas de keyframes

func _tl_x(t: float) -> float:
	var dur: float = max(Project.current_take().duration, 0.01)
	return TL_LABEL_W + 12.0 + (tracks_view.size.x - TL_LABEL_W - 26.0) * t / dur


func _tl_time(x: float) -> float:
	var dur: float = max(Project.current_take().duration, 0.01)
	return clamp((x - TL_LABEL_W - 12.0) / max(tracks_view.size.x - TL_LABEL_W - 26.0, 1.0) * dur, 0.0, dur)


## Trilhas mostradas: o selecionado e tudo que tem keyframes (na ordem da cena).
func _track_rows() -> Array:
	var rows := []
	for el in Project.current_take().elements:
		if el.id == selected_id or not Project.keys_for(el.id).is_empty():
			rows.append(el)
	if rows.size() > TL_ROWS:
		var sel := Project.find_element(selected_id)
		var cut := rows.slice(0, TL_ROWS)
		if not sel.is_empty() and not cut.has(sel):
			cut[TL_ROWS - 1] = sel
		rows = cut
	return rows


func _draw_tracks() -> void:
	var c := tracks_view
	var font := ThemeDB.fallback_font
	var dur: float = Project.current_take().duration
	var w := c.size.x
	c.draw_rect(Rect2(0, 0, w, c.size.y), Color("#1b1e24"))
	var step := 0.5 if dur <= 8.0 else (1.0 if dur <= 30.0 else 5.0)
	var t := 0.0
	while t <= dur + 0.001:
		var x := _tl_x(t)
		var whole := is_equal_approx(t, round(t))
		c.draw_line(Vector2(x, TL_RULER_H - (10 if whole else 5)), Vector2(x, TL_RULER_H), Color(1, 1, 1, 0.3), 1)
		if whole:
			c.draw_string(font, Vector2(x + 4, 15), "%ds" % int(round(t)), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.5))
		t += step
	var rows := _track_rows()
	if rows.is_empty():
		c.draw_string(font, Vector2(14, TL_RULER_H + 26), tr("TRACKS_HINT"), HORIZONTAL_ALIGNMENT_LEFT, w - 28, 15, Color(1, 1, 1, 0.5))
	for i in rows.size():
		var el: Dictionary = rows[i]
		var y := TL_RULER_H + i * TL_ROW_H
		var mid := y + TL_ROW_H * 0.5 - 1.0
		c.draw_rect(Rect2(0, y, w, TL_ROW_H - 2), Color(ACCENT, 0.2) if el.id == selected_id else Color(1, 1, 1, 0.03))
		c.draw_string(font, Vector2(10, y + 20), el.get("title", ""), HORIZONTAL_ALIGNMENT_LEFT, TL_LABEL_W - 16, 15, Color("#d7dbe0"))
		var keys := Project.keys_for(el.id)
		if keys.is_empty():
			c.draw_string(font, Vector2(TL_LABEL_W + 14, y + 20), tr("TRACK_EMPTY"), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.4))
		elif keys.size() >= 2:
			c.draw_line(Vector2(_tl_x(keys[0].t), mid), Vector2(_tl_x(keys[-1].t), mid), Color(1, 0.82, 0.4, 0.35), 2)
		for k in keys:
			var x := _tl_x(float(k.t))
			var r := 7.0
			var here: bool = abs(float(k.t) - time) < Anim.SAME_TIME
			c.draw_colored_polygon(PackedVector2Array([Vector2(x, mid - r), Vector2(x + r, mid), Vector2(x, mid + r), Vector2(x - r, mid)]),
				Color.WHITE if here else Color("#ffd166"))
	var px := _tl_x(time)
	c.draw_line(Vector2(px, 0), Vector2(px, c.size.y), ACCENT, 2)
	c.draw_colored_polygon(PackedVector2Array([Vector2(px - 7, 0), Vector2(px + 7, 0), Vector2(px, 10)]), ACCENT)


func _on_tracks_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_tl_press(event.position)
		elif tl_dragging:
			tl_dragging = false
			tl_key = {}
			_refresh_inspector()
			_changed()
	elif event is InputEventMouseMotion and tl_dragging:
		var t := _tl_time(event.position.x)
		if not tl_key.is_empty():
			# arrastar o losango muda o tempo do keyframe
			t = snappedf(t, 0.05)
			tl_key.t = t
			Project.keys_for(selected_id).sort_custom(func(a, b): return float(a.t) < float(b.t))
		_scrub(t)


func _tl_press(pos: Vector2) -> void:
	tl_key = {}
	var rows := _track_rows()
	var i := int(floor((pos.y - TL_RULER_H) / TL_ROW_H))
	if pos.y >= TL_RULER_H and i >= 0 and i < rows.size():
		var el: Dictionary = rows[i]
		if el.id != selected_id:
			_select(el.id)
		for k in Project.keys_for(el.id):
			if abs(_tl_x(float(k.t)) - pos.x) < 16.0:
				tl_key = k
	if pos.x > TL_LABEL_W:
		tl_dragging = true
		_scrub(float(tl_key.t) if not tl_key.is_empty() else _tl_time(pos.x))


# ---------------------------------------------------------------- sequência (montagem dos takes)

func _clips() -> Array:
	return Project.data.sequence.clips


func _seq_total() -> float:
	var total := 0.0
	for c in _clips():
		total += float(c.out) - float(c["in"])
	return total


func _seq_add() -> void:
	var take := Project.current_take()
	_clips().append({"id": Project.uid(), "takeId": take.id, "in": 0.0, "out": float(take.duration)})
	sel_clip = _clips().size() - 1
	seq_view.queue_redraw()
	_changed()


func _seq_split() -> void:
	var clips := _clips()
	if sel_clip < 0 or sel_clip >= clips.size():
		status_label.text = tr("SEQ_SELECT_FIRST")
		return
	var c: Dictionary = clips[sel_clip]
	if c.takeId != Project.current_take_id or time <= float(c["in"]) + 0.05 or time >= float(c.out) - 0.05:
		status_label.text = tr("SEQ_SPLIT_HINT")
		return
	clips.insert(sel_clip + 1, {"id": Project.uid(), "takeId": c.takeId, "in": snappedf(time, 0.01), "out": c.out})
	c.out = snappedf(time, 0.01)
	seq_view.queue_redraw()
	_changed()


func _seq_remove() -> void:
	if sel_clip >= 0 and sel_clip < _clips().size():
		_clips().remove_at(sel_clip)
		sel_clip = min(sel_clip, _clips().size() - 1)
		seq_view.queue_redraw()
		_changed()


func _seq_move(dir: int) -> void:
	var clips := _clips()
	var j := sel_clip + dir
	if sel_clip < 0 or j < 0 or j >= clips.size():
		return
	var tmp = clips[sel_clip]
	clips[sel_clip] = clips[j]
	clips[j] = tmp
	sel_clip = j
	seq_view.queue_redraw()
	_changed()


func _seq_select(i: int) -> void:
	sel_clip = i
	var c: Dictionary = _clips()[i]
	if c.takeId != Project.current_take_id:
		Project.select_take(c.takeId)
		_rebuild_all()
	_set_time(clamp(time, float(c["in"]), float(c.out)))


## Em que clipe cai o tempo t da sequência: [índice, tempo dentro do take].
func _seq_locate(t: float) -> Array:
	var clips := _clips()
	var acc := 0.0
	for i in clips.size():
		var d: float = float(clips[i].out) - float(clips[i]["in"])
		if t < acc + d or i == clips.size() - 1:
			return [i, float(clips[i]["in"]) + clamp(t - acc, 0.0, d)]
		acc += d
	return [-1, 0.0]


## Mostra a sequência no tempo t: troca de take quando muda de clipe e olha pela câmera que grava.
func _seq_apply(t: float) -> void:
	var loc := _seq_locate(t)
	if loc[0] < 0:
		return
	var c: Dictionary = _clips()[loc[0]]
	if c.takeId != Project.current_take_id or world.nodes.is_empty():
		Project.select_take(c.takeId)
		world.build(Project.current_take())
	world.set_gizmos_visible(false)
	var cam := Project.active_camera()
	if not cam.is_empty():
		world.cams[cam.id].current = true
	sel_clip = loc[0]
	time = loc[1]
	world.apply_time(Project.current_take(), time)


func _seq_toggle_play() -> void:
	if seq_playing:
		seq_playing = false
		_rebuild_all()
		return
	if _clips().is_empty():
		status_label.text = tr("SEQ_EMPTY")
		return
	playing = false
	play_button.icon = Icons.tex("play")
	seq_t = 0.0
	seq_playing = true
	_seq_apply(0.0)
	var r := Recorder.output_size(aspect, 1080)
	aspect_box.ratio = float(r.x) / r.y


func _seq_export() -> void:
	if _clips().is_empty() or recorder.recording:
		status_label.text = tr("SEQ_EMPTY")
		return
	playing = false
	seq_playing = false
	record_button.disabled = true
	var path := OS.get_user_data_dir().path_join("filme_%d.mp4" % Time.get_unix_time_from_system())
	recorder.record(sub_viewport, _seq_apply, _seq_total(), 30, path, Recorder.output_size(aspect, 1080))


func _draw_seq() -> void:
	var c := seq_view
	var font := ThemeDB.fallback_font
	c.draw_rect(Rect2(Vector2.ZERO, c.size), Color("#1b1e24"))
	var clips := _clips()
	if clips.is_empty():
		c.draw_string(font, Vector2(12, 28), tr("SEQ_EMPTY"), HORIZONTAL_ALIGNMENT_LEFT, c.size.x - 24, 15, Color(1, 1, 1, 0.5))
		return
	var total: float = max(_seq_total(), 0.01)
	var x := 0.0
	for i in clips.size():
		var cl: Dictionary = clips[i]
		var d: float = float(cl.out) - float(cl["in"])
		var wpx: float = c.size.x * d / total
		var num := int(Project.find_take(cl.takeId).get("number", 0))
		var rect := Rect2(x + 2, 3, wpx - 4, c.size.y - 6)
		c.draw_rect(rect, Color.from_hsv(fmod(0.55 + num * 0.17, 1.0), 0.45, 0.55))
		if i == sel_clip:
			c.draw_rect(rect, Color.WHITE, false, 2.0)
			if cl.takeId == Project.current_take_id and time >= float(cl["in"]) and time <= float(cl.out):
				var px: float = x + wpx * (time - float(cl["in"])) / max(d, 0.01)
				c.draw_line(Vector2(px, 0), Vector2(px, c.size.y), ACCENT, 2)
		c.draw_string(font, Vector2(x + 10, 27), "Take %d · %.1fs" % [num, d], HORIZONTAL_ALIGNMENT_LEFT, wpx - 16, 14, Color.WHITE)
		x += wpx


func _on_seq_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	var clips := _clips()
	var total: float = max(_seq_total(), 0.01)
	var x := 0.0
	for i in clips.size():
		var wpx: float = seq_view.size.x * (float(clips[i].out) - float(clips[i]["in"])) / total
		if event.position.x < x + wpx:
			_seq_select(i)
			return
		x += wpx


func _on_duration(val: float) -> void:
	if _updating_ui:
		return
	Project.current_take().duration = val
	_refresh_timeline()
	_changed()


func _set_time(t: float) -> void:
	_scrub(t)
	_refresh_inspector()


## Muda o tempo sem reconstruir o inspetor (usado enquanto arrasta).
func _scrub(t: float) -> void:
	time = clamp(t, 0.0, Project.current_take().duration)
	_apply_time()
	time_label.text = "%.2f / %.1fs" % [time, Project.current_take().duration]
	tracks_view.queue_redraw()
	seq_view.queue_redraw()


func _apply_time() -> void:
	world.apply_time(Project.current_take(), time)
	world.show_selection(selected_id)


func _toggle_play() -> void:
	playing = not playing
	play_button.icon = Icons.tex("pause" if playing else "play")
	if playing and time >= Project.current_take().duration - 0.01:
		time = 0.0


func _process(delta: float) -> void:
	if recorder.recording:
		return
	if seq_playing:
		seq_t += delta
		if seq_t >= _seq_total():
			seq_playing = false
			_rebuild_all()
		else:
			_seq_apply(seq_t)
			time_label.text = "%.1f / %.1fs" % [seq_t, _seq_total()]
			seq_view.queue_redraw()
		return
	if playing:
		var dur: float = Project.current_take().duration
		time += delta
		if time > dur:
			time = 0.0
		_scrub(time)
	if not view_camera:
		editor_camera.global_transform = orbit.xform()
	overlay.queue_redraw()


# ---------------------------------------------------------------- vista

func _set_mode(m: String) -> void:
	mode = m
	_update_hint()


func _toggle_view() -> void:
	view_camera = not view_camera
	_apply_view()


func _apply_view() -> void:
	if recorder and recorder.recording:
		return
	var cam_el := Project.active_camera()
	if view_camera and cam_el.is_empty():
		view_camera = false
		status_label.text = tr("NO_CAMERA")
	view_button.set_pressed_no_signal(view_camera)
	var area_size: Vector2 = aspect_box.size
	if view_camera:
		var r := Recorder.output_size(aspect, 1080)
		aspect_box.ratio = float(r.x) / r.y
		world.cams[cam_el.id].current = true
		world.set_gizmos_visible(false)
		pilot.from_xform(world.nodes[cam_el.id].global_transform, 3.0)
	else:
		aspect_box.ratio = area_size.x / max(area_size.y, 1.0)
		editor_camera.current = true
		world.set_gizmos_visible(true)
		world.show_selection(selected_id)
	camera_here_button.visible = not view_camera
	_update_hint()


func _update_hint() -> void:
	if view_camera:
		hint_label.text = tr("HINT_CAMERA")
	else:
		hint_label.text = tr("HINT_FREE") + " · " + tr("HINT_MODE_" + mode.to_upper())


## Coloca a câmera (selecionada ou a que grava) exatamente na vista atual.
func _camera_here() -> void:
	var el := Project.find_element(selected_id)
	if el.get("kind", "") != "camera":
		el = Project.active_camera()
	if el.is_empty():
		_add("camera_here")
		return
	var t := editor_camera.global_transform
	_commit(el, {"pos": t.origin, "rot": t.basis.get_euler() * 180.0 / PI})
	status_label.text = tr("CAMERA_PLACED") % el.title


# ---------------------------------------------------------------- gestos no viewport

func _to_subviewport(p: Vector2) -> Vector2:
	var r := vp_container.get_global_rect()
	var local := touch_layer.get_global_transform() * p - r.position
	return local * Vector2(sub_viewport.size) / r.size


func _ray(p: Vector2) -> Array:
	var cam := sub_viewport.get_camera_3d()
	var sp := _to_subviewport(p)
	return [cam.project_ray_origin(sp), cam.project_ray_normal(sp)]


func _ground_hit(p: Vector2, y: float):
	var r := _ray(p)
	return Plane(Vector3.UP, y).intersects_ray(r[0], r[1])


func _on_viewport_input(event: InputEvent) -> void:
	if recorder.recording:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			touches[event.index] = event.position
			if touches.size() == 1:
				_begin_one(event.position)
			elif touches.size() == 2:
				gesture = "two"
				_two_reset()
		else:
			touches.erase(event.index)
			if touches.is_empty():
				if gesture in ["orbit", ""] and not moved and Time.get_ticks_msec() - touch_start_ms < 400:
					_tap(event.position)
				if gesture in ["object", "axis"]:
					_refresh_inspector()
					_changed()
				active_axis = -1
				gesture = ""
			elif touches.size() == 1:
				gesture = "orbit_wait"
	elif event is InputEventScreenDrag:
		var last: Vector2 = touches.get(event.index, event.position)
		touches[event.index] = event.position
		if event.position.distance_to(touch_start) > 10:
			moved = true
		if gesture == "two" and touches.size() >= 2:
			_two_drag()
		elif gesture == "axis":
			_drag_axis(last, event.position)
		elif gesture == "object":
			_drag_object(last, event.position)
		elif gesture == "orbit" and moved:
			_orbit(event.position - last)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(0.9)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(1.1)
	elif event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			_orbit(event.relative)
		elif event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			_pan(event.relative)
	elif event is InputEventMagnifyGesture:
		_zoom(1.0 / event.factor)
	elif event is InputEventPanGesture:
		_pan(-event.delta * 6.0)


func _begin_one(p: Vector2) -> void:
	touch_start = p
	touch_start_ms = Time.get_ticks_msec()
	moved = false
	gesture = "orbit"
	active_axis = -1
	if view_camera or selected_id == "" or not world.nodes.has(selected_id):
		return
	var h := _gizmo_pick(p)
	if h >= 0:
		gesture = "axis"
		active_axis = h
		return
	var r := _ray(p)
	if world.pick(r[0], r[1], true) == selected_id:
		gesture = "object"
		var node: Node3D = world.nodes[selected_id]
		drag_plane_y = node.global_position.y
		drag_last_hit = _ground_hit(p, drag_plane_y)


func _tap(p: Vector2) -> void:
	if view_camera:
		return
	# toque num ponto do caminho leva o tempo para aquele keyframe
	var target := _key_target()
	if not target.is_empty():
		var cam := sub_viewport.get_camera_3d()
		for k in Project.keys_for(target.id):
			var wp := Anim.v3(k.get("pos", target.get("pos", [0, 0, 0])))
			if not cam.is_position_behind(wp) and _to_screen(wp).distance_to(p) < 22.0:
				_set_time(float(k.t))
				return
	var r := _ray(p)
	_select(world.pick(r[0], r[1], true))


# ---------------------------------------------------------------- setas, anéis e caminhos (desenhados por cima da cena)

func _to_screen(world_p: Vector3) -> Vector2:
	var sp := sub_viewport.get_camera_3d().unproject_position(world_p)
	var r := vp_container.get_global_rect()
	return overlay.get_global_transform().affine_inverse() * (r.position + sp * r.size / Vector2(sub_viewport.size))


func _gizmo_len(o: Vector3) -> float:
	return max(sub_viewport.get_camera_3d().global_position.distance_to(o) * 0.2, 0.05)


func _ring_points(o: Vector3, axis_i: int, radius: float) -> PackedVector2Array:
	var cam := sub_viewport.get_camera_3d()
	var u: Vector3 = AXES[(axis_i + 1) % 3]
	var w: Vector3 = AXES[(axis_i + 2) % 3]
	var pts := PackedVector2Array()
	for i in 49:
		var a := TAU * i / 48.0
		var wp := o + (u * cos(a) + w * sin(a)) * radius
		if not cam.is_position_behind(wp):
			pts.append(_to_screen(wp))
	return pts


static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))


## Qual seta (modo mover) ou anel (modo girar) está sob o dedo: 0=X, 1=Y, 2=Z, ou -1.
func _gizmo_pick(p: Vector2) -> int:
	if not mode in ["move", "rotate"]:
		return -1
	var node: Node3D = world.nodes.get(selected_id)
	var cam := sub_viewport.get_camera_3d()
	if node == null or cam.is_position_behind(node.global_position):
		return -1
	var o := node.global_position
	var len := _gizmo_len(o)
	var best := -1
	var best_d := 26.0
	for i in 3:
		var d := INF
		if mode == "move":
			var a := _to_screen(o)
			var b := _to_screen(o + AXES[i] * len)
			d = _seg_dist(p, a.lerp(b, 0.2), b)
		else:
			var pts := _ring_points(o, i, len)
			for j in range(1, pts.size()):
				d = min(d, _seg_dist(p, pts[j - 1], pts[j]))
		if d < best_d:
			best_d = d
			best = i
	return best


func _drag_axis(last: Vector2, p: Vector2) -> void:
	var el := Project.find_element(selected_id)
	var node: Node3D = world.nodes.get(selected_id)
	if el.is_empty() or node == null or active_axis < 0:
		return
	var v := _values(el)
	var o := node.global_position
	var axis: Vector3 = AXES[active_axis]
	if mode == "rotate":
		var c := _to_screen(o)
		var ang := wrapf((p - c).angle() - (last - c).angle(), -PI, PI)
		var sgn := 1.0 if axis.dot(sub_viewport.get_camera_3d().global_position - o) >= 0.0 else -1.0
		var rot: Vector3 = v.rot
		var b := Basis(axis, -ang * sgn) * Basis.from_euler(rot * PI / 180.0)
		_commit(el, {"rot": b.get_euler() * 180.0 / PI}, false)
	else:
		var sd := _to_screen(o + axis) - _to_screen(o)
		if sd.length_squared() < 1.0:
			return
		var pos: Vector3 = v.pos
		_commit(el, {"pos": pos + axis * ((p - last).dot(sd) / sd.length_squared())}, false)


func _draw_overlay() -> void:
	if view_camera or recorder.recording or seq_playing:
		return
	var cam := sub_viewport.get_camera_3d()
	if cam == null:
		return
	# caminhos: o do elemento em foco (amarelo, com os pontos) e os das câmeras (azul)
	var target := _key_target()
	for el in Project.current_take().elements:
		var keys := Project.keys_for(el.id)
		var is_target: bool = el.id == target.get("id", "")
		if keys.size() < 2 or not (is_target or el.kind == "camera"):
			continue
		var col := Color(1, 0.82, 0.4, 0.9) if is_target else Color(0.3, 0.62, 0.88, 0.8)
		var pts := PackedVector2Array()
		for i in 41:
			var wp: Vector3 = Anim.sample(el, keys, lerpf(float(keys[0].t), float(keys[-1].t), i / 40.0)).pos
			if cam.is_position_behind(wp):
				if pts.size() >= 2:
					overlay.draw_polyline(pts, col, 3.0, true)
				pts = PackedVector2Array()
			else:
				pts.append(_to_screen(wp))
		if pts.size() >= 2:
			overlay.draw_polyline(pts, col, 3.0, true)
		if is_target:
			for k in keys:
				var kp := Anim.v3(k.get("pos", el.get("pos", [0, 0, 0])))
				if not cam.is_position_behind(kp):
					var here: bool = abs(float(k.t) - time) < Anim.SAME_TIME
					overlay.draw_circle(_to_screen(kp), 9.0 if here else 7.0, Color.WHITE if here else Color("#ffd166"))
					overlay.draw_circle(_to_screen(kp), 3.0, Color("#16181d"))
	# setas de eixo (mover) ou anéis (girar) no selecionado
	var node: Node3D = world.nodes.get(selected_id)
	if node == null or not mode in ["move", "rotate"] or cam.is_position_behind(node.global_position):
		return
	var o := node.global_position
	var len := _gizmo_len(o)
	for i in 3:
		var col: Color = AXIS_COLORS[i]
		var width := 7.0 if i == active_axis else 4.5
		if mode == "move":
			var a := _to_screen(o)
			var b := _to_screen(o + AXES[i] * len)
			overlay.draw_line(a, b, col, width, true)
			var dir := (b - a).normalized()
			var n := Vector2(-dir.y, dir.x)
			overlay.draw_colored_polygon(PackedVector2Array([b + dir * 16.0, b + n * 9.0, b - n * 9.0]), col)
			overlay.draw_string(ThemeDB.fallback_font, b + dir * 22.0 + Vector2(-5, 6), ["X", "Y", "Z"][i], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, col)
		else:
			var pts := _ring_points(o, i, len)
			if pts.size() >= 2:
				overlay.draw_polyline(pts, col, width, true)
	overlay.draw_circle(_to_screen(o), 6.0, Color.WHITE)


func _drag_object(last: Vector2, p: Vector2) -> void:
	var el := Project.find_element(selected_id)
	if el.is_empty():
		return
	var v := _values(el)
	var d := p - last
	match mode:
		"move":
			var hit = _ground_hit(p, drag_plane_y)
			if hit != null and drag_last_hit != null:
				var delta: Vector3 = hit - drag_last_hit
				_commit(el, {"pos": v.pos + Vector3(delta.x, 0, delta.z)}, false)
			drag_last_hit = hit
		"height":
			_commit(el, {"pos": v.pos + Vector3(0, -d.y * 0.01, 0)}, false)
		"rotate":
			_commit(el, {"rot": v.rot + Vector3(0, -d.x * 0.5, 0)}, false)
		"scale":
			_commit(el, {"scale": v.scale * clamp(1.0 - d.y * 0.006, 0.5, 1.5)}, false)


func _two_reset() -> void:
	var pts := touches.values()
	two_last_center = (pts[0] + pts[1]) * 0.5
	two_last_dist = pts[0].distance_to(pts[1])


func _two_drag() -> void:
	var pts := touches.values()
	var center: Vector2 = (pts[0] + pts[1]) * 0.5
	var dist: float = pts[0].distance_to(pts[1])
	_pan(center - two_last_center)
	if two_last_dist > 10 and dist > 10:
		_zoom(two_last_dist / dist)
	two_last_center = center
	two_last_dist = dist


func _orbit(d: Vector2) -> void:
	if view_camera:
		pilot.look(d.x, d.y)
		_pilot_commit()
	else:
		orbit.orbit(d.x, d.y)


func _pan(d: Vector2) -> void:
	if view_camera:
		pilot.pan(d.x, d.y)
		_pilot_commit()
	else:
		orbit.pan(d.x, d.y)


func _zoom(f: float) -> void:
	if view_camera:
		pilot.dolly((f - 1.0) * 3.0)
		_pilot_commit()
	else:
		orbit.zoom(f)


## Na vista da câmera, os gestos movem a própria câmera da cena (com auto-key se ela tiver chaves).
func _pilot_commit() -> void:
	var el := Project.active_camera()
	if el.is_empty():
		return
	var t := pilot.xform()
	_commit(el, {"pos": t.origin, "rot": t.basis.get_euler() * 180.0 / PI}, false)


# ---------------------------------------------------------------- gravação

func _start_recording() -> void:
	var cam_el := Project.active_camera()
	if cam_el.is_empty() or recorder.recording:
		status_label.text = tr("NO_CAMERA")
		return
	playing = false
	play_button.icon = Icons.tex("play")
	record_button.disabled = true
	world.cams[cam_el.id].current = true
	world.set_gizmos_visible(false)
	var take := Project.current_take()
	var path := OS.get_user_data_dir().path_join("take_%d.mp4" % Time.get_unix_time_from_system())
	var size := Recorder.output_size(aspect, 1080)
	if "--record-test" in OS.get_cmdline_user_args():
		size = Recorder.output_size(aspect, 720)
	recorder.record(sub_viewport, func(t): world.apply_time(take, t), take.duration, 30, path, size)


func _on_recorded(path: String, error: String) -> void:
	record_button.disabled = false
	_rebuild_all()
	status_label.text = tr("RECORD_DONE") if error == "" else error
	if error == "" and Engine.has_singleton(Recorder.NATIVE_SINGLETON):
		var video: Object = Engine.get_singleton(Recorder.NATIVE_SINGLETON)
		var gerr: String = video.save_to_gallery(path)
		if gerr == "pending":  # iOS: a permissão da galeria é assíncrona
			gerr = await video.gallery_saved
		status_label.text = tr("RECORD_DONE") + (" · " + tr("SAVED_TO_GALLERY") if gerr == "" else " · " + gerr)
	print("RECORDED ", path, " ", error)
	if "--record-test" in OS.get_cmdline_user_args():
		get_tree().quit(0 if error == "" else 1)


# ---------------------------------------------------------------- prints para conferência (desktop/CI)

func _take_shot(path: String, extra: Array) -> void:
	if "select" in extra:
		_select(Project.cameras()[0].id)
	if "light" in extra:
		for e in Project.current_take().elements:
			if e.kind == "light":
				_select(e.id)
				break
	if "camera" in extra:
		view_camera = true
		_apply_view()
	if "mid" in extra:
		_set_time(2.0)
	if "rotate" in extra:
		mode_buttons["rotate"].button_pressed = true
		_set_mode("rotate")
	if "anim" in extra:
		# anima a Ana andando: tempo em 2 s e 4 s, movendo pelo auto-key; monta uma sequência com corte
		var ana: Dictionary = Project.current_take().elements[0]
		_select(ana.id)
		_set_time(2.0)
		_commit(ana, {"pos": Vector3(-1.5, 0, 1.0)})
		_set_time(4.0)
		_commit(ana, {"pos": Vector3(-2.5, 0, -1.0)})
		_set_time(1.5)
		_seq_add()
		_seq_split()
		Project.duplicate_take(Project.current_take_id)
		_rebuild_all()
		_seq_add()
		_select(ana.id)
		_set_time(2.0)
	var ai := extra.find("ai")
	if ai >= 0:
		_open_ai()
		ai_panel.url_edit.text = extra[ai + 1]
		ai_panel.key_edit.text = "teste"
		ai_panel.provider_select.select(2)
		ai_panel.prompt_edit.text = "cadeira de madeira"
		if "panel" in extra:
			await get_tree().create_timer(0.5).timeout
		else:
			ai_panel.generate()
			await ai_panel.model_ready
			print("AI importou: ", Project.current_take().elements[-1].title, " status=", status_label.text)
			for i in 10:
				await get_tree().process_frame
	if "export" in extra:
		_seq_export()
		await recorder.finished
		print("EXPORT quadros=", int(ceil(_seq_total() * 30)))
	for i in 20:
		await get_tree().process_frame
	if "drag" in extra:
		# simula: tocar na Ana, arrastar 200 px para a direita, soltar; depois toque no vazio
		await get_tree().process_frame
		var ana: Dictionary = Project.current_take().elements[0]
		_select(ana.id)
		var before := Anim.v3(ana.pos)
		var sp := editor_camera.unproject_position(world.nodes[ana.id].global_position + Vector3(0, 1.6, 0))
		var r := vp_container.get_global_rect()
		var p0 := touch_layer.get_global_transform().affine_inverse() * (r.position + sp * r.size / Vector2(sub_viewport.size))
		var ev := InputEventScreenTouch.new()
		ev.pressed = true
		ev.position = p0
		_on_viewport_input(ev)
		for i in 10:
			var d := InputEventScreenDrag.new()
			d.position = p0 + Vector2(6 * (i + 1), -15 * (i + 1))
			_on_viewport_input(d)
		ev = InputEventScreenTouch.new()
		ev.pressed = false
		ev.position = p0 + Vector2(200, 0)
		_on_viewport_input(ev)
		print("DRAG ana ", before, " -> ", Anim.v3(ana.pos), " selecionado=", selected_id == ana.id)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("SHOT ", path)
	get_tree().quit()
