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
const TL_LABEL_W := 150.0
const TL_RULER_H := 24.0
const TL_CLIP_H := 54.0
const TL_ROW_H := 28.0
const TL_ROWS := 3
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
var play_button: Button
var tracks_view: Control
var overlay: Control
var auto_key := true
var ai_panel: AiPanel
var active_axis := -1
var tl_mode := ""            # "", "scrub", "key", "trim_l", "trim_r", "clip"
var tl_moved := false
var tl_press_x := 0.0
var tl_press_clip := -1
var tl_drop := -1
var tl_trim0 := {}
var tl_zoom := 1.0
var tl_scroll := 0.0
var tl_key := {}
var sel_clip := -1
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
	if "--record-test" in args or ("--shot" in args and not "raffi" in args):
		load_demo()
	elif "raffi" in args or Project.load_from(SAVE_PATH) != "":
		# primeira vez (sem projeto salvo): abre a cena do Raffi no píer
		SampleRaffi.build()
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
	pm.add_item(tr("MENU_RAFFI"), 3)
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
	var rec := MenuButton.new()
	rec.text = tr("RECORD")
	rec.icon = Icons.tex("record", Icons.RED)
	rec.flat = false
	rec.custom_minimum_size = Vector2(48, 48)
	rec.get_popup().add_theme_font_size_override("font_size", 19)
	rec.get_popup().add_item(tr("RECORD_FILM"), 0)
	rec.get_popup().add_item(tr("RECORD_SCENE"), 1)
	rec.get_popup().id_pressed.connect(_on_record_menu)
	record_button = rec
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
	var ai := _ibtn("sparkle", tr("AI_BUTTON"), _open_ai, false, Icons.YELLOW)
	ai.add_theme_color_override("font_color", Icons.YELLOW)
	v.add_child(ai)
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
	# linha das cenas: tocar o filme, criar, cortar, duplicar, mover e excluir cenas
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	play_button = _ibtn("play", "", _toggle_play)
	play_button.custom_minimum_size = Vector2(64, 48)
	row.add_child(play_button)
	time_label = Label.new()
	time_label.custom_minimum_size = Vector2(118, 0)
	time_label.add_theme_font_size_override("font_size", 18)
	row.add_child(time_label)
	var add := MenuButton.new()
	add.text = tr("SCENE_ADD")
	add.icon = Icons.tex("plus")
	add.flat = false
	add.custom_minimum_size = Vector2(48, 48)
	var pm := add.get_popup()
	pm.add_theme_font_size_override("font_size", 19)
	pm.add_item(tr("SCENE_ADD_AFTER"), 0)
	pm.add_item(tr("SCENE_ADD_BEFORE"), 1)
	pm.add_separator()
	pm.add_item(tr("SCENE_ADD_EMPTY"), 2)
	pm.id_pressed.connect(func(id): _scene_add(["after", "before", "empty"][id]))
	row.add_child(add)
	row.add_child(_ibtn("cut", tr("SEQ_SPLIT"), _seq_split))
	row.add_child(_ibtn("copy", tr("DUPLICATE"), _scene_duplicate))
	row.add_child(_ibtn("arrow_left", "", func(): _seq_move(-1)))
	row.add_child(_ibtn("arrow_right", "", func(): _seq_move(1)))
	row.add_child(_ibtn("trash", tr("SCENE_DELETE"), _scene_delete))
	row.add_child(_spacer())
	var dl := Label.new()
	dl.text = tr("SCENE_DURATION")
	row.add_child(dl)
	duration_spin = SpinBox.new()
	duration_spin.min_value = 0.2
	duration_spin.max_value = 120
	duration_spin.step = 0.1
	duration_spin.suffix = "s"
	duration_spin.custom_minimum_size = Vector2(110, 48)
	duration_spin.value_changed.connect(_on_duration)
	row.add_child(duration_spin)
	row.add_child(_ibtn("zoom_out", "", func(): _tl_set_zoom(tl_zoom / 1.6)))
	row.add_child(_ibtn("zoom_in", "", func(): _tl_set_zoom(tl_zoom * 1.6)))

	tracks_view = Control.new()
	tracks_view.custom_minimum_size = Vector2(0, TL_RULER_H + TL_CLIP_H + TL_ROWS * TL_ROW_H + 4)
	tracks_view.clip_contents = true
	tracks_view.draw.connect(_draw_timeline)
	tracks_view.gui_input.connect(_on_tl_input)
	v.add_child(tracks_view)

	# linha dos keyframes: os pontos por onde o selecionado passa dentro da cena
	var krow := HBoxContainer.new()
	krow.add_theme_constant_override("separation", 8)
	v.add_child(krow)
	krow.add_child(_ibtn("prev_key", "", func(): _jump_key(-1)))
	var addk := _ibtn("key", tr("KEY_ADD"), _add_key, false, Icons.YELLOW)
	addk.add_theme_color_override("font_color", Color("#ffd166"))
	krow.add_child(addk)
	krow.add_child(_ibtn("next_key", "", func(): _jump_key(1)))
	krow.add_child(_ibtn("close", tr("KEY_REMOVE"), _remove_key))
	var auto := CheckButton.new()
	auto.text = tr("AUTO_KEY")
	auto.button_pressed = auto_key
	auto.focus_mode = Control.FOCUS_NONE
	auto.toggled.connect(func(on): auto_key = on)
	krow.add_child(auto)
	var tip := Label.new()
	tip.text = tr("TL_TIP")
	tip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tip.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tip.add_theme_font_size_override("font_size", 14)
	tip.add_theme_color_override("font_color", Color(1, 1, 1, 0.45))
	krow.add_child(tip)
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
		3:
			SampleRaffi.build()
			selected_id = ""
		2:
			DirAccess.make_dir_recursive_absolute(SAVE_PATH.get_base_dir())
			status_label.text = tr("SAVED") if Project.save_to(SAVE_PATH) == OK else tr("SAVE_FAILED")
	time = 0.0
	_rebuild_all()
	_changed()


func _rebuild_all() -> void:
	_ensure_sequence()
	world.build(Project.current_take())
	if Project.find_element(selected_id).is_empty():
		selected_id = ""
	_refresh_outliner()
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
		ai_panel.parts_ready.connect(_add_parts)
	# no alto da tela, para o teclado do iPad não cobrir os campos
	ai_panel.popup(Rect2i(int(size.x * 0.5) - 330, 24, 660, 0))
	ai_panel.reset_size()


## Objeto montado pela IA com formas simples: entra na cena na frente da vista, já selecionado.
func _add_parts(title: String, parts: Array, prompt: String) -> void:
	ai_panel.hide()
	var front := orbit.pivot
	front.y = 0
	var el := Project.add_element({"kind": "object", "shape": "parts", "title": title, "color": "#9aa5b1",
		"pos": Anim.arr(front), "rot": [0, 0, 0], "scale": [1, 1, 1], "props": {"parts": parts, "prompt": prompt}})
	_rebuild_all()
	_select(el.id)
	status_label.text = tr("AI_ADDED") % title
	_changed()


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
	if el.kind == "object" or el.kind == "character":
		var lock := CheckButton.new()
		lock.text = tr("LOCKED")
		lock.button_pressed = el.get("locked", false)
		lock.toggled.connect(func(on): el.locked = on; world.nodes[el.id].set_meta("locked", on); _changed())
		inspector.add_child(lock)
	if el.kind != "camera" and not el.get("shape", "") in ["parts", "glb"]:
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


# ---------------------------------------------------------------- filme: cenas em ordem numa linha só
#
# O filme é a lista de cenas (clipes) em ordem. Cada cena aponta para um take e usa o trecho
# [in, out] dele. `time` é o tempo dentro do take atual; o tempo do filme sai de _film_t().

func _clips() -> Array:
	return Project.data.sequence.clips


func _clip_len(c: Dictionary) -> float:
	return float(c.out) - float(c["in"])


func _seq_total() -> float:
	var total := 0.0
	for c in _clips():
		total += _clip_len(c)
	return total


func _clip_start(i: int) -> float:
	var acc := 0.0
	var clips := _clips()
	for j in min(i, clips.size()):
		acc += _clip_len(clips[j])
	return acc


func _cur_clip() -> Dictionary:
	return _clips()[sel_clip]


func _film_t() -> float:
	return _clip_start(sel_clip) + time - float(_cur_clip()["in"])


## Garante que o filme tem todas as cenas do projeto (projetos antigos tinham a sequência vazia)
## e que a cena selecionada é a do take aberto.
func _ensure_sequence() -> void:
	if not Project.data.has("sequence"):
		Project.data.sequence = {"clips": [], "audio": []}
	var clips := _clips()
	var takes := {}
	var order := []
	for s in Project.data.scenes:
		for t in s.takes:
			takes[t.id] = t
			order.append(t.id)
	for i in range(clips.size() - 1, -1, -1):
		if not takes.has(clips[i].get("takeId", "")):
			clips.remove_at(i)
	var used := {}
	for c in clips:
		used[c.takeId] = true
		c["in"] = max(float(c.get("in", 0.0)), 0.0)
		c.out = max(float(c.get("out", 0.0)), float(c["in"]) + 0.2)
	for id in order:
		if not used.has(id):
			clips.append({"id": Project.uid(), "takeId": id, "in": 0.0, "out": float(takes[id].duration)})
	if sel_clip < 0 or sel_clip >= clips.size() or clips[sel_clip].takeId != Project.current_take_id:
		sel_clip = -1
		for i in clips.size():
			if clips[i].takeId == Project.current_take_id:
				sel_clip = i
				break
		if sel_clip < 0:
			sel_clip = 0
			Project.select_take(clips[0].takeId)
	time = clamp(time, float(clips[sel_clip]["in"]), float(clips[sel_clip].out))


## Em que cena cai o tempo t do filme: [índice, tempo dentro do take].
func _seq_locate(t: float) -> Array:
	var clips := _clips()
	var acc := 0.0
	for i in clips.size():
		var d := _clip_len(clips[i])
		if t < acc + d or i == clips.size() - 1:
			return [i, float(clips[i]["in"]) + clamp(t - acc, 0.0, d)]
		acc += d
	return [-1, 0.0]


## Abre a cena i no editor (troca o cenário se ela é de outro take).
func _enter_clip(i: int) -> void:
	sel_clip = i
	var c: Dictionary = _clips()[i]
	if c.takeId != Project.current_take_id:
		Project.select_take(c.takeId)
		world.build(Project.current_take())
		if Project.find_element(selected_id).is_empty():
			selected_id = ""
		_refresh_outliner()
		_apply_view()
		_refresh_inspector()
	_updating_ui = true
	duration_spin.value = _clip_len(c)
	_updating_ui = false


## Leva o cursor para o tempo ft do filme, entrando na cena que estiver lá.
func _film_seek(ft: float) -> void:
	var loc := _seq_locate(clamp(ft, 0.0, _seq_total()))
	if loc[0] != sel_clip:
		_enter_clip(loc[0])
	_scrub(loc[1])


## Amostra o filme no tempo t para gravar: troca de cena e olha pela câmera que grava.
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


func _on_record_menu(id: int) -> void:
	if id == 0:
		_seq_export()
	else:
		_start_recording()


## Grava o filme inteiro, cena após cena.
func _seq_export() -> void:
	if recorder.recording:
		return
	playing = false
	play_button.icon = Icons.tex("play")
	record_button.disabled = true
	var path := OS.get_user_data_dir().path_join("filme_%d.mp4" % Time.get_unix_time_from_system())
	recorder.record(sub_viewport, _seq_apply, _seq_total(), 30, path, Recorder.output_size(aspect, 1080))


func _film_changed() -> void:
	_rebuild_all()
	_changed()


## Cena nova: "after"/"before" continuam do ponto em que a cena atual termina/começa
## (mesmo cenário, tudo parado, sem keyframes); "empty" só leva as câmeras e as luzes.
func _scene_add(where: String) -> void:
	var c := _cur_clip()
	var at: float = float(c["in"]) if where == "before" else float(c.out)
	var take := Project.new_take(c.takeId, at, where == "empty")
	var i := sel_clip if where == "before" else sel_clip + 1
	if where == "empty":
		i = _clips().size()
	_clips().insert(i, {"id": Project.uid(), "takeId": take.id, "in": 0.0, "out": float(take.duration)})
	Project.select_take(take.id)
	sel_clip = i
	time = 0.0
	_film_changed()
	status_label.text = tr("SCENE_ADDED") % (i + 1)


func _scene_duplicate() -> void:
	var c := _cur_clip()
	var take := Project.duplicate_take(c.takeId)
	_clips().insert(sel_clip + 1, {"id": Project.uid(), "takeId": take.id, "in": c["in"], "out": c.out})
	sel_clip += 1
	time = float(c["in"])
	_film_changed()


func _scene_delete() -> void:
	var clips := _clips()
	if clips.size() <= 1:
		status_label.text = tr("SCENE_LAST")
		return
	var gone: Dictionary = clips[sel_clip]
	clips.remove_at(sel_clip)
	if clips.all(func(c): return c.takeId != gone.takeId):
		Project.remove_take(gone.takeId)
	sel_clip = min(sel_clip, clips.size() - 1)
	Project.select_take(clips[sel_clip].takeId)
	time = float(clips[sel_clip]["in"])
	_film_changed()


## Corta a cena no cursor: vira duas cenas, cada uma com um pedaço do tempo.
func _seq_split() -> void:
	var c := _cur_clip()
	if time <= float(c["in"]) + 0.1 or time >= float(c.out) - 0.1:
		status_label.text = tr("SEQ_SPLIT_HINT")
		return
	var cut := snappedf(time, 0.01)
	_clips().insert(sel_clip + 1, {"id": Project.uid(), "takeId": c.takeId, "in": cut, "out": c.out})
	c.out = cut
	sel_clip += 1
	time = cut
	_film_changed()


func _seq_move(dir: int) -> void:
	_clip_move_to(sel_clip, sel_clip + (2 if dir > 0 else -1))


## Move a cena i para a posição `slot` (0 = antes da primeira, n = depois da última).
func _clip_move_to(i: int, slot: int) -> void:
	var clips := _clips()
	slot = clamp(slot, 0, clips.size())
	var j := slot if slot <= i else slot - 1
	if j == i:
		return
	var current: Dictionary = _cur_clip()
	var c: Dictionary = clips[i]
	clips.remove_at(i)
	clips.insert(j, c)
	sel_clip = clips.find(current)
	_refresh_timeline()
	_changed()


func _on_duration(val: float) -> void:
	if _updating_ui:
		return
	_clip_set_out(_cur_clip(), float(_cur_clip()["in"]) + val)
	_scrub(time)
	_changed()


## Fim da cena. Passar do fim do take estica o take (a cena fica mais longa de verdade).
func _clip_set_out(c: Dictionary, out: float) -> void:
	c.out = clamp(snappedf(out, 0.1), float(c["in"]) + 0.2, 120.0)
	var take := Project.find_take(c.takeId)
	take.duration = max(float(take.duration), float(c.out))


func _refresh_timeline() -> void:
	_updating_ui = true
	duration_spin.value = _clip_len(_cur_clip())
	_updating_ui = false
	time_label.text = "%.1f / %.1fs" % [_film_t(), _seq_total()]
	tracks_view.queue_redraw()


# ---------------------------------------------------------------- desenho e toque da linha do tempo

func _tl_x0() -> float:
	return TL_LABEL_W + 8.0


func _tl_area_w() -> float:
	return max(tracks_view.size.x - _tl_x0() - 14.0, 10.0)


func _tl_pps() -> float:
	return _tl_area_w() * tl_zoom / max(_seq_total(), 0.01)


## x na tela de um tempo do filme, e o inverso.
func _tl_fx(ft: float) -> float:
	return _tl_x0() + (ft - tl_scroll) * _tl_pps()


func _tl_ft(x: float) -> float:
	return clamp(tl_scroll + (clamp(x, _tl_x0(), _tl_x0() + _tl_area_w()) - _tl_x0()) / _tl_pps(), 0.0, _seq_total())


## x de um tempo do take atual (para os keyframes da cena selecionada).
func _tl_x(t: float) -> float:
	return _tl_fx(_clip_start(sel_clip) + t - float(_cur_clip()["in"]))


func _tl_set_zoom(z: float) -> void:
	tl_zoom = clamp(z, 1.0, 24.0)
	tl_scroll = _film_t() - _tl_area_w() / _tl_pps() * 0.5
	_tl_follow()
	tracks_view.queue_redraw()


## Mantém o cursor à vista quando a linha do tempo está ampliada.
func _tl_follow() -> void:
	var visible_s := _tl_area_w() / _tl_pps()
	var ft := _film_t()
	if ft < tl_scroll:
		tl_scroll = ft
	elif ft > tl_scroll + visible_s:
		tl_scroll = ft - visible_s
	tl_scroll = clamp(tl_scroll, 0.0, max(_seq_total() - visible_s, 0.0))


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


func _clip_color(c: Dictionary) -> Color:
	var n := int(Project.find_take(c.takeId).get("number", 0))
	return Color.from_hsv(fmod(0.55 + n * 0.17, 1.0), 0.45, 0.55)


func _draw_timeline() -> void:
	var c := tracks_view
	var font := ThemeDB.fallback_font
	var w := c.size.x
	var clips := _clips()
	var pps := _tl_pps()
	var rows_y := TL_RULER_H + TL_CLIP_H
	c.draw_rect(Rect2(0, 0, w, c.size.y), Color("#1b1e24"))
	# régua em segundos do filme
	var step := 0.5
	for s in [0.5, 1.0, 2.0, 5.0, 10.0, 30.0, 60.0]:
		step = s
		if s * pps >= 56.0:
			break
	var t: float = floor(tl_scroll / step) * step
	while t <= _seq_total() + 0.001:
		var x := _tl_fx(t)
		if x > w:
			break
		c.draw_line(Vector2(x, TL_RULER_H - 9), Vector2(x, TL_RULER_H), Color(1, 1, 1, 0.3), 1)
		c.draw_string(font, Vector2(x + 4, 15), ("%ds" % int(t)) if step >= 1.0 else ("%.1fs" % t), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.5))
		t += step
	# cenas
	var acc := 0.0
	for i in clips.size():
		var cl: Dictionary = clips[i]
		var d := _clip_len(cl)
		var rect := Rect2(_tl_fx(acc) + 1.5, TL_RULER_H + 3, d * pps - 3, TL_CLIP_H - 8)
		var dragging: bool = tl_mode == "clip" and tl_moved and i == tl_press_clip
		var col := _clip_color(cl)
		c.draw_style_box(_clip_box(Color(col, 0.45) if dragging else col, i == sel_clip), rect)
		if rect.size.x > 40:
			c.draw_string(font, rect.position + Vector2(14, 19), tr("SCENE_N") % (i + 1), HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 24, 15, Color.WHITE)
			c.draw_string(font, rect.position + Vector2(14, 36), "%.1fs" % d, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 24, 12, Color(1, 1, 1, 0.7))
		if i == sel_clip:
			# alças para aparar o começo e o fim
			for hx in [rect.position.x, rect.end.x - 9.0]:
				c.draw_rect(Rect2(hx, rect.position.y, 9, rect.size.y), Color.WHITE)
				c.draw_line(Vector2(hx + 4.5, rect.position.y + 12), Vector2(hx + 4.5, rect.end.y - 12), Color("#1b1e24"), 2)
			# a área dos keyframes fica embaixo da cena selecionada
			c.draw_rect(Rect2(rect.position.x, rows_y, rect.size.x, TL_ROWS * TL_ROW_H), Color(col, 0.16))
		acc += d
	if tl_mode == "clip" and tl_moved and tl_drop >= 0:
		var dx := _tl_fx(_clip_start(tl_drop))
		c.draw_line(Vector2(dx, TL_RULER_H), Vector2(dx, rows_y), Color("#ffd166"), 4)
	# keyframes da cena selecionada
	var cur := _cur_clip()
	var rows := _track_rows()
	for i in rows.size():
		var el: Dictionary = rows[i]
		var y := rows_y + i * TL_ROW_H
		var mid := y + TL_ROW_H * 0.5 - 1.0
		if el.id == selected_id:
			c.draw_rect(Rect2(0, y, w, TL_ROW_H - 2), Color(ACCENT, 0.2))
		var keys := Project.keys_for(el.id).filter(func(k): return float(k.t) >= float(cur["in"]) - 0.001 and float(k.t) <= float(cur.out) + 0.001)
		if keys.is_empty():
			c.draw_string(font, Vector2(max(_tl_x(float(cur["in"])), _tl_x0()) + 10, y + 19), tr("TRACK_EMPTY"), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.4))
		elif keys.size() >= 2:
			c.draw_line(Vector2(_tl_x(keys[0].t), mid), Vector2(_tl_x(keys[-1].t), mid), Color(1, 0.82, 0.4, 0.35), 2)
		for k in keys:
			var x := _tl_x(float(k.t))
			var r := 7.0
			var here: bool = abs(float(k.t) - time) < Anim.SAME_TIME
			c.draw_colored_polygon(PackedVector2Array([Vector2(x, mid - r), Vector2(x + r, mid), Vector2(x, mid + r), Vector2(x - r, mid)]),
				Color.WHITE if here else Color("#ffd166"))
	# cursor
	var px := _tl_fx(_film_t())
	c.draw_line(Vector2(px, 0), Vector2(px, c.size.y), ACCENT, 2)
	c.draw_colored_polygon(PackedVector2Array([Vector2(px - 7, 0), Vector2(px + 7, 0), Vector2(px, 10)]), ACCENT)
	# coluna dos nomes, por cima do que rolou para a esquerda
	c.draw_rect(Rect2(0, 0, _tl_x0() - 4, c.size.y), Color("#1b1e24"))
	c.draw_string(font, Vector2(10, TL_RULER_H + 32), tr("FILM"), HORIZONTAL_ALIGNMENT_LEFT, TL_LABEL_W - 16, 16, Color("#d7dbe0"))
	for i in rows.size():
		var y := rows_y + i * TL_ROW_H
		c.draw_string(font, Vector2(10, y + 19), rows[i].get("title", ""), HORIZONTAL_ALIGNMENT_LEFT, TL_LABEL_W - 16, 14,
			Color.WHITE if rows[i].id == selected_id else Color("#d7dbe0"))
	if rows.is_empty():
		c.draw_string(font, Vector2(10, rows_y + 19), tr("KEYS_LABEL"), HORIZONTAL_ALIGNMENT_LEFT, TL_LABEL_W - 16, 14, Color(1, 1, 1, 0.4))
		c.draw_string(font, Vector2(_tl_x0() + 10, rows_y + 44), tr("TRACKS_HINT"), HORIZONTAL_ALIGNMENT_LEFT, _tl_area_w() - 20, 14, Color(1, 1, 1, 0.45))


func _clip_box(col: Color, selected: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(7)
	if selected:
		sb.set_border_width_all(2)
		sb.border_color = Color.WHITE
	return sb


func _clip_at(x: float) -> int:
	var ft := tl_scroll + (x - _tl_x0()) / _tl_pps()
	if ft < 0.0 or ft > _seq_total():
		return -1
	return _seq_locate(ft)[0]


func _on_tl_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_tl_press(event.position)
		elif tl_mode != "":
			_tl_release(event.position)
	elif event is InputEventMouseMotion and tl_mode != "":
		_tl_drag(event.position)


func _tl_press(pos: Vector2) -> void:
	tl_key = {}
	tl_mode = ""
	tl_moved = false
	tl_press_x = pos.x
	var rows_y := TL_RULER_H + TL_CLIP_H
	var row := int(floor((pos.y - rows_y) / TL_ROW_H))
	var rows := _track_rows()
	if pos.y >= rows_y and row >= 0 and row < rows.size() and rows[row].id != selected_id:
		_select(rows[row].id)
	if pos.x < _tl_x0() - 4:
		return
	if pos.y < TL_RULER_H:
		tl_mode = "scrub"
		_film_seek(_tl_ft(pos.x))
	elif pos.y < rows_y:
		var xs := _tl_fx(_clip_start(sel_clip))
		var xe := xs + _clip_len(_cur_clip()) * _tl_pps()
		var grab: float = min(22.0, (xe - xs) * 0.35)
		tl_trim0 = _cur_clip().duplicate()
		if pos.x >= xe - grab and pos.x <= xe + 14:
			tl_mode = "trim_r"
		elif pos.x >= xs - 14 and pos.x <= xs + grab:
			tl_mode = "trim_l"
		else:
			tl_press_clip = _clip_at(pos.x)
			if tl_press_clip >= 0:
				tl_mode = "clip"
	else:
		if row >= 0 and row < rows.size():
			for k in Project.keys_for(rows[row].id):
				if abs(_tl_x(float(k.t)) - pos.x) < 16.0 and float(k.t) >= float(_cur_clip()["in"]) - 0.001 and float(k.t) <= float(_cur_clip().out) + 0.001:
					tl_key = k
		if tl_key.is_empty():
			tl_mode = "scrub"
			_film_seek(_tl_ft(pos.x))
		else:
			tl_mode = "key"
			_scrub(float(tl_key.t))


func _tl_drag(pos: Vector2) -> void:
	var c := _cur_clip()
	var d: float = (pos.x - tl_press_x) / _tl_pps()
	match tl_mode:
		"scrub":
			_film_seek(_tl_ft(pos.x))
		"key":
			# arrastar o losango muda o tempo do keyframe, sem sair da cena
			var t: float = clamp(snappedf(float(c["in"]) + _tl_ft(pos.x) - _clip_start(sel_clip), 0.05), float(c["in"]), float(c.out))
			tl_key.t = t
			Project.keys_for(selected_id).sort_custom(func(a, b): return float(a.t) < float(b.t))
			_scrub(t)
		"trim_r":
			_clip_set_out(c, float(tl_trim0.out) + d)
			_scrub(min(time, float(c.out)))
			_refresh_timeline()
		"trim_l":
			c["in"] = clamp(snappedf(float(tl_trim0["in"]) + d, 0.1), 0.0, float(c.out) - 0.2)
			_scrub(max(time, float(c["in"])))
			_refresh_timeline()
		"clip":
			if abs(pos.x - tl_press_x) > 12.0:
				tl_moved = true
			if tl_moved:
				# posição de encaixe: a divisa entre cenas mais perto do dedo
				var best := 0
				var best_d := INF
				for j in _clips().size() + 1:
					var bd: float = abs(_tl_fx(_clip_start(j)) - pos.x)
					if bd < best_d:
						best_d = bd
						best = j
				tl_drop = best
				tracks_view.queue_redraw()


func _tl_release(pos: Vector2) -> void:
	var m := tl_mode
	tl_mode = ""
	if m == "clip":
		if tl_moved and tl_drop >= 0:
			_clip_move_to(tl_press_clip, tl_drop)
		else:
			_film_seek(_tl_ft(pos.x))
		tl_drop = -1
	tl_key = {}
	_tl_follow()
	_refresh_timeline()
	_refresh_inspector()
	_changed()


# ---------------------------------------------------------------- tempo

func _set_time(t: float) -> void:
	_scrub(t)
	_refresh_inspector()


## Muda o tempo dentro da cena atual, sem reconstruir o inspetor (usado enquanto arrasta).
func _scrub(t: float) -> void:
	var c := _cur_clip()
	time = clamp(t, float(c["in"]), float(c.out))
	_apply_time()
	time_label.text = "%.1f / %.1fs" % [_film_t(), _seq_total()]
	if tl_mode == "":
		_tl_follow()
	tracks_view.queue_redraw()


func _apply_time() -> void:
	world.apply_time(Project.current_take(), time)
	world.show_selection(selected_id)


## Toca o filme a partir do cursor, passando de cena em cena.
func _toggle_play() -> void:
	playing = not playing
	play_button.icon = Icons.tex("pause" if playing else "play")
	if playing and _film_t() >= _seq_total() - 0.02:
		_film_seek(0.0)


func _process(delta: float) -> void:
	if recorder.recording:
		return
	if playing:
		var ft := _film_t() + delta
		if ft >= _seq_total():
			playing = false
			play_button.icon = Icons.tex("play")
			_film_seek(_seq_total())
			_refresh_inspector()
		else:
			_film_seek(ft)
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
	if view_camera or recorder.recording:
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
	var clip := _cur_clip()
	var from: float = float(clip["in"])
	recorder.record(sub_viewport, func(t): world.apply_time(take, from + t), _clip_len(clip), 30, path, size)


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
	var at := extra.find("at")
	if at >= 0:
		_film_seek(float(extra[at + 1]))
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
		_seq_split()
		_scene_duplicate()
		_select(ana.id)
		_set_time(2.0)
	if "tl" in extra:
		# linha do filme por toques simulados: cena nova depois, esticar pela borda, arrastar para o começo
		for i in 3:
			await get_tree().process_frame
		_scene_add("after")
		var n := _clips().size()
		var moved_id: String = _cur_clip().id
		var y := TL_RULER_H + TL_CLIP_H * 0.5
		var xe := _tl_fx(_clip_start(sel_clip) + _clip_len(_cur_clip()))
		var before := _clip_len(_cur_clip())
		_tl_press(Vector2(xe - 4, y))
		_tl_drag(Vector2(xe - 4 - _tl_pps() * 1.5, y))
		_tl_release(Vector2(xe - 4 - _tl_pps() * 1.5, y))
		print("TL aparar: ", before, " -> ", _clip_len(_cur_clip()), " modo era trim")
		var xm := _tl_fx(_clip_start(sel_clip) + _clip_len(_cur_clip()) * 0.5)
		_tl_press(Vector2(xm, y))
		_tl_drag(Vector2(_tl_x0() + 30, y))
		_tl_drag(Vector2(_tl_x0() + 2, y))
		_tl_release(Vector2(_tl_x0() + 2, y))
		print("TL reordenar: cenas=", n, " a cena nova agora é a nº ", _clips().find(_cur_clip()) + 1, " mesma=", _cur_clip().id == moved_id)
		_film_seek(_seq_total() * 0.6)
		print("TL cursor em ", snappedf(_film_t(), 0.01), " de ", _seq_total(), " cena ", sel_clip + 1)
	var cl := extra.find("claude")
	if cl >= 0:
		_open_ai()
		ai_panel.api_base = extra[cl + 1]
		ai_panel.mode_select.select(0)
		ai_panel._show_mode()
		ai_panel.claude_key_edit.text = "teste"
		ai_panel.prompt_edit.text = "banco de praça de madeira"
		if "panel" in extra:
			await get_tree().create_timer(0.5).timeout
		else:
			ai_panel.generate()
			await ai_panel.parts_ready
			var got: Dictionary = Project.current_take().elements[-1]
			print("CLAUDE importou: ", got.title, " partes=", got.props.parts.size(), " status=", status_label.text)
			for i in 10:
				await get_tree().process_frame
	var ai := extra.find("ai")
	if ai >= 0:
		_open_ai()
		ai_panel.url_edit.text = extra[ai + 1]
		ai_panel.key_edit.text = "teste"
		ai_panel.mode_select.select(1)
		ai_panel._show_mode()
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
