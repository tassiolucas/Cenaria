extends Control
## Editor do Cenaria: cena (lista de elementos), viewport 3D, inspetor e linha do tempo.
## Gestos no viewport: 1 dedo gira a vista (ou move o objeto selecionado), 2 dedos arrastam e
## aproximam, toque rápido seleciona. Na vista da câmera, os gestos pilotam a câmera.
## Linha de comando: `-- --record-test` grava a cena de demonstração; `-- --shot arquivo.png` tira um print.

const SAVE_PATH := "user://projects/atual.json"
const ACCENT := Color("#e07a5f")
const MODES := ["move", "height", "rotate", "scale"]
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
var time_slider: HSlider
var time_label: Label
var duration_spin: SpinBox
var key_strip: Control
var key_label: Label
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
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("#16181d")
	panel.set_content_margin_all(10)
	t.set_stylebox("panel", "PanelContainer", panel)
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
	menu.text = "☰ " + tr("APP_NAME")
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
	view_button = _btn("🎥 " + tr("VIEW_CAMERA"), _toggle_view, true)
	h.add_child(view_button)
	var asp := OptionButton.new()
	asp.custom_minimum_size = Vector2(110, 48)
	asp.focus_mode = Control.FOCUS_NONE
	for a in ASPECTS:
		asp.add_item(a)
	asp.item_selected.connect(func(i): aspect = ASPECTS[i]; _apply_view())
	h.add_child(asp)
	record_button = _btn("● " + tr("RECORD"), _start_recording)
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
	add.text = "＋ " + tr("ADD")
	add.flat = false
	add.custom_minimum_size = Vector2(48, 48)
	var pm := add.get_popup()
	pm.add_theme_font_size_override("font_size", 19)
	var items := [["ADD_BOX", "box"], ["ADD_SPHERE", "sphere"], ["ADD_CYLINDER", "cylinder"], ["ADD_WALL", "plane"],
		["ADD_CHARACTER", "character"], ["-", ""], ["MENU_ADD_CAMERA", "camera"], ["ADD_CAMERA_HERE", "camera_here"],
		["-", ""], ["ADD_SPOT", "spot"], ["ADD_POINT", "point"], ["ADD_SUN", "sun"], ["-", ""], ["MENU_IMPORT", "import"]]
	for i in items.size():
		if items[i][0] == "-":
			pm.add_separator()
		else:
			pm.add_item(tr(items[i][0]), i)
	pm.id_pressed.connect(func(id): _add(items[id][1]))
	head.add_child(add)
	v.add_child(head)
	outliner = ItemList.new()
	outliner.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outliner.add_theme_font_size_override("font_size", 18)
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
	camera_here_button = _btn("📍 " + tr("CAMERA_HERE"), _camera_here)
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
	take_select.custom_minimum_size = Vector2(120, 48)
	take_select.focus_mode = Control.FOCUS_NONE
	take_select.item_selected.connect(func(i): Project.select_take(take_select.get_item_metadata(i)); _rebuild_all())
	row.add_child(take_select)
	row.add_child(_btn("⧉ " + tr("TAKE_DUPLICATE"), func(): Project.duplicate_take(Project.current_take_id); _rebuild_all(); _changed()))
	play_button = _btn("▶", _toggle_play)
	play_button.custom_minimum_size = Vector2(64, 48)
	row.add_child(play_button)
	time_label = Label.new()
	time_label.custom_minimum_size = Vector2(110, 0)
	time_label.add_theme_font_size_override("font_size", 18)
	row.add_child(time_label)
	var slider_box := VBoxContainer.new()
	slider_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider_box.add_theme_constant_override("separation", 0)
	row.add_child(slider_box)
	key_strip = Control.new()
	key_strip.custom_minimum_size = Vector2(0, 18)
	key_strip.draw.connect(_draw_keys)
	key_strip.gui_input.connect(_on_strip_input)
	slider_box.add_child(key_strip)
	time_slider = HSlider.new()
	time_slider.step = 0.01
	time_slider.custom_minimum_size = Vector2(0, 30)
	time_slider.value_changed.connect(_on_slider)
	slider_box.add_child(time_slider)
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

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 8)
	v.add_child(row2)
	row2.add_child(_btn("◀◆", func(): _jump_key(-1)))
	var addk := _btn("◆ " + tr("KEY_ADD"), _add_key)
	addk.add_theme_color_override("font_color", Color("#ffd166"))
	row2.add_child(addk)
	row2.add_child(_btn("◆▶", func(): _jump_key(1)))
	row2.add_child(_btn("✕ " + tr("KEY_REMOVE"), _remove_key))
	key_label = Label.new()
	key_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
	key_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	key_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row2.add_child(key_label)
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

const KIND_ICON := {"camera": "🎥", "light": "💡", "character": "🧍", "object": "📦"}


func _refresh_outliner() -> void:
	outliner.clear()
	var active: Dictionary = Project.active_camera()
	for el in Project.current_take().elements:
		var label: String = KIND_ICON.get(el.kind, "📦") + "  " + el.get("title", "?")
		if el.kind == "camera" and el.id == active.get("id", ""):
			label += "  ●"
		if not Project.keys_for(el.id).is_empty():
			label += "  ◆"
		var i := outliner.add_item(label)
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
	presets.text = tr("PRESETS") + " ▾"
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
	inspector.add_child(_btn("📍 " + tr("CAMERA_HERE"), _camera_here))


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
	if keys.is_empty():
		el.pos = Anim.arr(v.pos)
		el.rot = Anim.arr(v.rot)
		el.scale = Anim.arr(v.scale)
		if el.kind == "camera":
			el.props = el.get("props", {})
			el.props.lens = v.lens
	else:
		Anim.set_key(keys, _key_from(el, v))
		_refresh_timeline()
	_apply_time()
	if refresh_inspector:
		_refresh_inspector()
	_changed()


func _key_from(el: Dictionary, v: Dictionary) -> Dictionary:
	var k := {"t": snappedf(time, 0.01), "pos": Anim.arr(v.pos), "rot": Anim.arr(v.rot), "scale": Anim.arr(v.scale)}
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
	time_slider.max_value = dur
	time_slider.value = time
	duration_spin.value = dur
	time_label.text = "%.2f / %.1fs" % [time, dur]
	_updating_ui = false
	var el := _key_target()
	if el.is_empty():
		key_label.text = tr("KEYS_NONE")
	else:
		var n := Project.keys_for(el.id).size()
		key_label.text = tr("KEYS_OF") % [el.get("title", ""), n] + ("" if n > 0 else " · " + tr("KEYS_HINT"))
	key_strip.queue_redraw()


func _draw_keys() -> void:
	var w := key_strip.size.x
	var dur: float = max(Project.current_take().duration, 0.01)
	var grabber := 8.0
	var el := _key_target()
	var keys := Project.keys_for(el.get("id", "")) if not el.is_empty() else []
	var x_now := grabber + (w - 2 * grabber) * time / dur
	key_strip.draw_line(Vector2(x_now, 0), Vector2(x_now, key_strip.size.y), ACCENT, 2)
	for k in keys:
		var x := grabber + (w - 2 * grabber) * float(k.t) / dur
		var y := key_strip.size.y * 0.5
		var r := 6.0
		var pts := PackedVector2Array([Vector2(x, y - r), Vector2(x + r, y), Vector2(x, y + r), Vector2(x - r, y)])
		key_strip.draw_colored_polygon(pts, Color("#ffd166"))


func _on_strip_input(event: InputEvent) -> void:
	var pos = null
	if event is InputEventScreenTouch and event.pressed:
		pos = event.position
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		pos = event.position
	if pos == null:
		return
	var dur: float = Project.current_take().duration
	var t: float = clamp((pos.x - 8.0) / max(key_strip.size.x - 16.0, 1.0) * dur, 0.0, dur)
	# encosta na chave mais próxima, se estiver perto
	var el := _key_target()
	for k in Project.keys_for(el.get("id", "")) if not el.is_empty() else []:
		if abs(float(k.t) - t) < dur * 0.03:
			t = float(k.t)
	_set_time(t)


func _on_slider(val: float) -> void:
	if not _updating_ui:
		_set_time(val)


func _on_duration(val: float) -> void:
	if _updating_ui:
		return
	Project.current_take().duration = val
	_refresh_timeline()
	_changed()


func _set_time(t: float) -> void:
	time = clamp(t, 0.0, Project.current_take().duration)
	_apply_time()
	_refresh_timeline()
	_refresh_inspector()


func _apply_time() -> void:
	world.apply_time(Project.current_take(), time)
	world.show_selection(selected_id)


func _toggle_play() -> void:
	playing = not playing
	play_button.text = "❚❚" if playing else "▶"
	if playing and time >= Project.current_take().duration - 0.01:
		time = 0.0


func _process(delta: float) -> void:
	if playing and not recorder.recording:
		var dur: float = Project.current_take().duration
		time += delta
		if time > dur:
			time = 0.0
		world.apply_time(Project.current_take(), time)
		world.show_selection(selected_id)
		_updating_ui = true
		time_slider.value = time
		time_label.text = "%.2f / %.1fs" % [time, dur]
		_updating_ui = false
		key_strip.queue_redraw()
	if not view_camera:
		editor_camera.global_transform = orbit.xform()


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
				if gesture == "object":
					_refresh_inspector()
					_changed()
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
	if view_camera or selected_id == "":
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
	var r := _ray(p)
	_select(world.pick(r[0], r[1], true))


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
	play_button.text = "▶"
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
	_apply_view()
	_apply_time()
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
			d.position = p0 + Vector2(20 * (i + 1), 0)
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
