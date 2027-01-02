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
const TL_PPS_MAX := 260.0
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
var outliner: ElementList
var inspector: VBoxContainer
var mode_buttons := {}
var view_button: Button
var record_button: Button
var status_label: Label
var hint_label: Label
var play_button: Button
var tracks_view: Control
var overlay: Control
var auto_key := false   # desligado ao abrir: mexer num objeto parado fora do início não cria animação sem querer
var ai_panel: AiPanel
var active_axis := -1
var tl_mode := ""            # "", "scrub", "key", "trim_l", "trim_r", "clip"
var tl_moved := false
var tl_press_x := 0.0
var tl_press_clip := -1
var tl_drop := -1
var tl_trim0 := {}
var tl_retime0 := {}
var nav_pan := false
var nav_zoom_dir := 0
var pan_button: Button
var project_panel: PopupPanel
var corrections: CorrectionPanel
var picking_video := false   # o seletor do iPad devolve projetos e vídeos pelo mesmo sinal
var load_error := ""
# anotações para a IA, roteiro e exportação
signal export_finished(dir: String, error: String)
# conector do Claude Desktop (só no computador, desligado até a pessoa ligar)
const CONNECTOR_CFG := "user://conector.cfg"
var inspector_panel: Control
var middle_row: HBoxContainer
var chat_panel: ChatPanel
var chat_button: Button
var control: ControlServer
var remote: RemoteControl
const NOTE_COLOR := Color("#7fd1ff")
const CAPTION_SECONDS := 2.5   # quanto tempo o comentário de um keyframe fica na tela
const FIX_MENU := 100         # item "Correções do vídeo" do menu Gravar
const ZIP_MENU := 10          # ids do menu Gravar a partir daqui: ZIP para a IA, um por perfil de modelo
const DEPTH_NEAR := 0.5        # metros: daqui para perto, a profundidade é branca
const MAX_STILLS := 48
var notes_panel: NotesPanel
var notes_el_id := ""
var notes_dirty := false
var script_panel: ScriptPanel
var caption_box: PanelContainer
var caption_label: Label
var exporting := false
var export_step := ""
var export_height := 1080
var last_export_dir := ""
var project_list: VBoxContainer
var tl_pps := 0.0             # pixels por segundo (0 = ajustar para o filme caber)
var tl_auto_fit := true      # o filme inteiro fica à vista até o usuário dar zoom por conta própria
var tl_scroll := 0.0
var tl_touches := {}         # dedos na linha do tempo
var tl_started := false      # o arrasto passou do limiar (antes disso é só um toque)
var tl_press_pos := Vector2.ZERO
var tl_row_id := ""
var tl_max_touches := 0
var tl_touch_ms := 0
var tl_any_moved := false
var tl_p_active := false
var tl_p_cx := 0.0
var tl_p_dist := 0.0
var tl_p_cx0 := 0.0
var tl_p_dist0 := 0.0
var tl_last_tap_ms := 0
var tl_key := {}
var sel_clip := -1
var time_label: Label
var duration_spin: SpinBox
var camera_here_button: Button
var save_timer: Timer
var _updating_ui := false

# gestos
var touches := {}           # índice do dedo -> posição atual
var touch_origin := {}      # índice do dedo -> onde encostou
var gesture := ""           # "", "nav" (girar/olhar), "axis", "object", "two", "idle"
var touch_start := Vector2.ZERO
var touch_start_ms := 0
var moved := false          # algum dedo saiu do lugar (então não é toque)
var drag_index := -1        # o dedo que conduz o gesto de um dedo
var max_touches := 0
var two_active := false
var two_start_center := Vector2.ZERO
var two_start_dist := 0.0
var last_touch_ms := 0
var lock_hint_ms := 0

# vista da câmera: os dedos movem os objetos (padrão, câmera parada) ou a própria câmera
var cam_pilot := false
var pilot_bar: PanelContainer
var pilot_buttons := {}
var corner_box: HBoxContainer
var frame_button: Button

# monitor da câmera (o que ela vê, na vista livre)
var pip_enabled := true
var pip_box: PanelContainer
var pip_view: TextureRect
var pip_viewport: SubViewport
var pip_cam: Camera3D
var pip_label: Label

# desfazer/refazer
var history := History.new()
var hist_timer: Timer
var undo_button: Button
var redo_button: Button
var history_menu: MenuButton
var main_menu: PopupMenu
var help_panel: PopupPanel
var toast_box: PanelContainer
var toast_label: Label
var toast_tween: Tween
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
	if is_pc() and not ("--shot" in cli or "--record-test" in cli):
		get_window().min_size = Vector2i(1100, 760)
		get_window().mode = Window.MODE_MAXIMIZED
	_build_layout()
	# o monitor olha para o mesmo mundo 3D da área principal
	pip_viewport.world_3d = sub_viewport.find_world_3d()
	pip_cam.current = true
	recorder = Recorder.new()
	add_child(recorder)
	recorder.progress.connect(func(f, total): status_label.text = "%s %d/%d" % [export_step if exporting else tr("RECORDING"), f, total])
	recorder.encoding.connect(func(): status_label.text = tr("EXPORT_STEP_ENCODE"))
	save_timer = Timer.new()
	save_timer.one_shot = true
	save_timer.wait_time = 1.0
	save_timer.timeout.connect(func(): DirAccess.make_dir_recursive_absolute(SAVE_PATH.get_base_dir()); Project.save_to(SAVE_PATH))
	add_child(save_timer)
	hist_timer = Timer.new()
	hist_timer.one_shot = true
	hist_timer.wait_time = 0.4
	hist_timer.timeout.connect(_history_commit)
	add_child(hist_timer)

	var args := OS.get_cmdline_user_args()
	# "saved" nos prints: abre como o app abre no aparelho, pelo projeto salvo
	if "--record-test" in args or ("--shot" in args and not "raffi" in args and not "saved" in args):
		load_demo()
	elif "raffi" in args:
		SampleRaffi.build()
	else:
		# antes de qualquer coisa, guarda uma cópia do projeto como está no aparelho
		var copied := ProjectFile.backup(SAVE_PATH)
		var err := Project.load_from(SAVE_PATH)
		if err != "":
			# primeira vez (sem projeto salvo) ou arquivo ilegível: começa num projeto novo, vazio
			_blank_project()
			if FileAccess.file_exists(SAVE_PATH):
				load_error = tr("LOAD_FAILED") % copied.get_file()
	_rebuild_all()
	history.reset(Project.data, _history_ctx())
	_refresh_history_buttons()
	remote = RemoteControl.new(self)
	control = ControlServer.new()
	control.handler = remote.run
	control.activity.connect(func(cmd): if not cmd.begins_with("ver_"): _toast(tr("CONNECTOR_ACT") % cmd.replace("_", " ")))
	add_child(control)
	if "--conector" in args:
		print("CONECTOR ", control.start())
	elif is_pc() and not ("--shot" in args or "--record-test" in args):
		var cfg := ConfigFile.new()
		if cfg.load(CONNECTOR_CFG) == OK and cfg.get_value("conector", "ligado", false):
			_set_connector(true, false)
	if load_error != "":
		_toast.call_deferred(load_error)
	if "--record-test" in args:
		_start_recording.call_deferred()
	var shot := args.find("--shot")
	if shot >= 0 and shot + 1 < args.size():
		_take_shot.call_deferred(args[shot + 1], args.slice(shot + 2))


## Conversa com o Claude: ocupa o lugar do painel de propriedades, para a cena continuar à vista.
func _toggle_chat() -> void:
	if chat_panel == null:
		chat_panel = ChatPanel.new(remote.run)
		chat_panel.visible = false
		chat_panel.closed.connect(_toggle_chat)
		middle_row.add_child(chat_panel)
	chat_panel.visible = not chat_panel.visible
	inspector_panel.visible = not chat_panel.visible
	chat_button.set_pressed_no_signal(chat_panel.visible)
	_apply_view.call_deferred()


## O arquivo do conector que o instalador põe ao lado do programa.
static func _connector_file() -> String:
	return OS.get_executable_path().get_base_dir().path_join("cenaria.mcpb")


func _set_connector(on: bool, tell := true) -> void:
	var err := ""
	if on:
		err = control.start()
	else:
		control.stop()
	var i := main_menu.get_item_index(9)
	if i >= 0:
		main_menu.set_item_checked(i, control.running())
	var cfg := ConfigFile.new()
	cfg.set_value("conector", "ligado", control.running())
	cfg.save(CONNECTOR_CFG)
	if err != "":
		_toast(tr("CONNECTOR_FAIL") % err)
	elif tell:
		_toast(tr("CONNECTOR_ON" if on else "CONNECTOR_OFF"))


## Ao sair do app (ou perder o foco): salva na hora, sem esperar o temporizador, e esquece
## dedos que ficaram "na tela" (o sistema pode não avisar que eles soltaram).
func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_CLOSE_REQUEST]:
		touches.clear()
		touch_origin.clear()
		tl_touches.clear()
		gesture = ""
		tl_mode = ""
		if save_timer != null and not save_timer.is_stopped():
			save_timer.stop()
			DirAccess.make_dir_recursive_absolute(SAVE_PATH.get_base_dir())
			Project.save_to(SAVE_PATH)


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
	inspector_panel = _build_inspector_panel()
	middle.add_child(inspector_panel)
	middle_row = middle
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
	main_menu = pm
	pm.add_theme_font_size_override("font_size", 19)
	pm.add_item(tr("MENU_NEW_PROJECT"), 0)
	pm.add_separator()
	pm.add_item(tr("MENU_SAVE"), 2)
	pm.add_item(tr("MENU_SAVE_COPY"), 6)
	pm.add_item(tr("MENU_OPEN"), 7)
	pm.add_item(tr("MENU_EXPORT"), 11)
	pm.add_item(tr("MENU_IMPORT_PROJECT"), 12)
	pm.add_separator()
	pm.add_check_item(tr("MENU_MONITOR"), 4)
	pm.set_item_checked(pm.get_item_index(4), pip_enabled)
	pm.add_item(tr("MENU_HELP"), 5)
	if is_pc():
		pm.add_item(tr("MENU_FOLDER"), 8)
		pm.add_separator()
		pm.add_check_item(tr("MENU_CONNECTOR"), 9)
		if FileAccess.file_exists(_connector_file()):
			pm.add_item(tr("MENU_CONNECTOR_INSTALL"), 10)
	pm.add_separator()
	pm.add_item("Cenaria · " + BuildInfo.LABEL, 99)
	pm.set_item_disabled(pm.get_item_index(99), true)
	pm.id_pressed.connect(_on_main_menu)
	h.add_child(menu)
	undo_button = _ibtn("undo", "", _undo)
	h.add_child(undo_button)
	redo_button = _ibtn("redo", "", _redo)
	h.add_child(redo_button)
	history_menu = MenuButton.new()
	history_menu.icon = Icons.tex("history")
	history_menu.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	history_menu.flat = false
	history_menu.custom_minimum_size = Vector2(48, 48)
	history_menu.get_popup().add_theme_font_size_override("font_size", 18)
	history_menu.about_to_popup.connect(_fill_history_menu)
	history_menu.get_popup().id_pressed.connect(_history_goto)
	h.add_child(history_menu)
	h.add_child(_spacer())
	var group := ButtonGroup.new()
	for m in MODES:
		var b := _btn(tr("MODE_" + m.to_upper()), func(): _set_mode(m), true)
		b.button_group = group
		b.button_pressed = m == mode
		mode_buttons[m] = b
		h.add_child(b)
	h.add_child(_spacer())
	chat_button = _ibtn("sparkle", "Claude", _toggle_chat, true, Icons.YELLOW)
	h.add_child(chat_button)
	h.add_child(_ibtn("script", tr("SCRIPT_BUTTON"), _open_script))
	# só o ícone: a barra não tem largura para mais um rótulo no iPad (também está no menu Gravar)
	var fix := _ibtn("fix", "", _open_corrections)
	fix.tooltip_text = tr("FIX_TITLE")
	h.add_child(fix)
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
	rec.get_popup().add_separator()
	rec.get_popup().add_item(tr("RECORD_PACKAGE"), 2)
	rec.get_popup().add_item(tr("RECORD_PACKAGE_SCENE"), 3)
	rec.get_popup().add_separator()
	var profiles := Shots.profiles()
	for i in profiles.size():
		rec.get_popup().add_item(tr("RECORD_ZIP") % (profiles[i].name if profiles[i].name != "" else tr("ZIP_GENERIC")), ZIP_MENU + i)
	rec.get_popup().add_separator()
	rec.get_popup().add_item(tr("FIX_TITLE") + "…", FIX_MENU)
	rec.get_popup().id_pressed.connect(_on_record_menu)
	record_button = rec
	record_button.add_theme_color_override("font_color", Color("#ff6b6b"))
	h.add_child(record_button)
	return p


func _build_outliner() -> Control:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(274, 0)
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
	outliner = ElementList.new()
	outliner.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outliner.picked.connect(_select)
	outliner.lock_pressed.connect(_toggle_lock)
	outliner.eye_pressed.connect(_toggle_hidden)
	outliner.double_tapped.connect(func(id): _select(id); _frame(id))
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
	editor_camera.far = 2000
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
	hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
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
	# legenda de direção: o comentário do keyframe aparece na hora dele (fica fora da gravação)
	caption_box = PanelContainer.new()
	caption_box.add_theme_stylebox_override("panel", _pill_box(Color(0.05, 0.06, 0.08, 0.86), 10.0, Color(NOTE_COLOR, 0.6)))
	caption_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	caption_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	caption_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	caption_box.offset_top = -76
	caption_box.offset_bottom = -76
	caption_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption_box.visible = false
	caption_label = Label.new()
	caption_label.custom_minimum_size = Vector2(520, 0)
	caption_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption_label.add_theme_font_size_override("font_size", 16)
	caption_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption_box.add_child(caption_label)
	area.add_child(caption_box)
	# canto de baixo, vista livre: levar a vista até o selecionado e pôr a câmera na vista atual
	corner_box = HBoxContainer.new()
	corner_box.add_theme_constant_override("separation", 8)
	_pin_bottom_right(corner_box)
	# navegação sem pinça: serve para um dedo só e para o ponteiro do trackpad
	pan_button = _ibtn("hand", "", func(): nav_pan = pan_button.button_pressed; _update_hint(), true)
	pan_button.tooltip_text = tr("NAV_PAN")
	corner_box.add_child(pan_button)
	for z in [["zoom_out", 1], ["zoom_in", -1]]:
		var zb := _ibtn(z[0], "", func(): pass)
		zb.button_down.connect(func(): nav_zoom_dir = z[1])
		zb.button_up.connect(func(): nav_zoom_dir = 0)
		corner_box.add_child(zb)
	frame_button = _ibtn("target", tr("FRAME"), func(): _frame(selected_id))
	corner_box.add_child(frame_button)
	camera_here_button = _ibtn("pin", tr("CAMERA_HERE"), _camera_here)
	corner_box.add_child(camera_here_button)
	area.add_child(corner_box)
	# canto de baixo, vista da câmera: o que os dedos movem (os objetos ou a própria câmera)
	pilot_bar = PanelContainer.new()
	pilot_bar.add_theme_stylebox_override("panel", _pill_box(Color(0.09, 0.1, 0.12, 0.9)))
	_pin_bottom_right(pilot_bar)
	var ph := HBoxContainer.new()
	ph.add_theme_constant_override("separation", 8)
	var pl := Label.new()
	pl.text = tr("FINGERS_MOVE")
	pl.add_theme_font_size_override("font_size", 15)
	ph.add_child(pl)
	var pg := ButtonGroup.new()
	for key in ["objects", "camera"]:
		var b := _ibtn("box" if key == "objects" else "camera", tr("FINGERS_" + key.to_upper()), func(): _set_pilot(key == "camera"), true)
		b.button_group = pg
		b.button_pressed = key == "objects"
		pilot_buttons[key] = b
		ph.add_child(b)
	pilot_bar.add_child(ph)
	pilot_bar.visible = false
	area.add_child(pilot_bar)
	# monitor: o que a câmera que grava vê, enquanto se trabalha na vista livre
	pip_box = PanelContainer.new()
	pip_box.add_theme_stylebox_override("panel", _pill_box(Color(0.05, 0.05, 0.06, 0.95), 8.0, Color(1, 1, 1, 0.28), 6.0))
	pip_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	pip_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	pip_box.offset_left = -12
	pip_box.offset_right = -12
	pip_box.offset_top = 12
	pip_box.offset_bottom = 12
	pip_box.gui_input.connect(_on_pip_input)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 3)
	pv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pip_view = TextureRect.new()
	pip_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pip_view.stretch_mode = TextureRect.STRETCH_SCALE
	pip_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pip_view.custom_minimum_size = Vector2(288, 162)
	pip_viewport = SubViewport.new()
	pip_viewport.size = Vector2i(576, 324)
	pip_viewport.msaa_3d = Viewport.MSAA_2X
	pip_view.add_child(pip_viewport)
	pip_cam = Camera3D.new()
	pip_cam.cull_mask = 1   # sem a camada dos auxiliares de edição
	pip_cam.keep_aspect = Camera3D.KEEP_WIDTH
	pip_cam.near = 0.05
	pip_viewport.add_child(pip_cam)
	pip_view.texture = pip_viewport.get_texture()
	pv.add_child(pip_view)
	pip_label = Label.new()
	pip_label.add_theme_font_size_override("font_size", 13)
	pip_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.7))
	pip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pv.add_child(pip_label)
	pip_box.add_child(pv)
	area.add_child(pip_box)
	# aviso rápido no alto, à esquerda (desfeito, refeito, dicas)
	toast_box = PanelContainer.new()
	toast_box.add_theme_stylebox_override("panel", _pill_box(Color(0.09, 0.1, 0.12, 0.94), 16.0))
	toast_box.position = Vector2(12, 66)   # logo abaixo da dica, longe do monitor
	toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_label = Label.new()
	toast_label.add_theme_font_size_override("font_size", 16)
	toast_box.add_child(toast_label)
	toast_box.visible = false
	area.add_child(toast_box)
	return area


func _pin_bottom_right(c: Control) -> void:
	c.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	c.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	c.grow_vertical = Control.GROW_DIRECTION_BEGIN
	c.offset_left = -14
	c.offset_right = -14
	c.offset_top = -14
	c.offset_bottom = -14


func _pill_box(bg: Color, radius := 10.0, border := Color.TRANSPARENT, margin := 10.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(int(radius))
	sb.set_content_margin_all(margin)
	if border.a > 0.0:
		sb.set_border_width_all(1)
		sb.border_color = border
	return sb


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
	pm.add_separator()
	pm.add_item(tr("SCENE_JOIN"), 3)
	pm.id_pressed.connect(func(id):
		if id == 3:
			_scene_join()
		else:
			_scene_add(["after", "before", "empty"][id]))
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
	row.add_child(_ibtn("zoom_out", "", func(): _tl_zoom_step(1.0 / 1.5)))
	row.add_child(_ibtn("fit", "", _tl_fit))
	row.add_child(_ibtn("zoom_in", "", func(): _tl_zoom_step(1.5)))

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
	var noteb := _ibtn("note", tr("NOTE_BUTTON"), _open_notes, false, Icons.BLUE)
	noteb.add_theme_color_override("font_color", NOTE_COLOR)
	krow.add_child(noteb)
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
	_keep_continuity()
	status_label.text = ""   # o aviso da última gravação sai quando o trabalho continua
	save_timer.start()
	hist_timer.start()   # junta as mudanças de um mesmo gesto num passo só do histórico


## Quem continua a cena anterior acompanha o fim dela. Se a pessoa mexeu no começo de uma dessas,
## ela vira corte, com aviso.
func _keep_continuity() -> void:
	for b in Continuity.sync(Project.data):
		Continuity.cut(_clips()[b.index])
		_toast(tr("CUT_NOW") % [b.index + 1, b.index, ", ".join(PackedStringArray(b.what))])
	if tracks_view != null:
		tracks_view.queue_redraw()


## "Emendar com a anterior": o começo desta cena passa a ser o fim da anterior.
func _scene_join() -> void:
	if sel_clip <= 0:
		_toast(tr("JOIN_FIRST"))
		return
	Continuity.join(Project.data, sel_clip)
	time = float(_cur_clip()["in"])
	_film_changed()
	_toast(tr("JOINED") % [sel_clip + 1, sel_clip])


# ---------------------------------------------------------------- desfazer e refazer

func _history_ctx() -> Dictionary:
	var clips: Array = Project.data.get("sequence", {}).get("clips", [])
	return {"clip": clips[sel_clip].get("id", "") if sel_clip >= 0 and sel_clip < clips.size() else "", "time": time}


## Há um dedo na tela? (com folga: um toque que nunca "soltou" não trava o histórico para sempre)
func _gesture_active() -> bool:
	return (not touches.is_empty() or not tl_touches.is_empty()) and Time.get_ticks_msec() - last_touch_ms < 3000


## Fecha as mudanças pendentes num passo do histórico. Um gesto inteiro vira um passo só.
func _history_commit() -> void:
	if _gesture_active():
		hist_timer.start()
		return
	hist_timer.stop()
	if history.commit(Project.data, _history_ctx()):
		_refresh_history_buttons()


func _history_gesture_end() -> void:
	if not hist_timer.is_stopped():
		_history_commit()


func _refresh_history_buttons() -> void:
	undo_button.disabled = not history.can_undo()
	redo_button.disabled = not history.can_redo()


func _hist_text(label: Array) -> String:
	var s := tr(label[0])
	return s % label[1] if "%s" in s else s


func _undo() -> void:
	if recorder.recording:
		return
	hist_timer.stop()
	history.commit(Project.data, _history_ctx())
	var step := history.undo()
	if step.is_empty():
		_toast(tr("HIST_NOTHING_UNDO"))
		return
	_history_apply(step, tr("HIST_UNDONE") % _hist_text(step.label))


func _redo() -> void:
	if recorder.recording:
		return
	hist_timer.stop()
	history.commit(Project.data, _history_ctx())
	var step := history.redo()
	if step.is_empty():
		_refresh_history_buttons()
		_toast(tr("HIST_NOTHING_REDO"))
		return
	_history_apply(step, tr("HIST_REDONE") % _hist_text(step.label))


func _fill_history_menu() -> void:
	hist_timer.stop()
	if history.commit(Project.data, _history_ctx()):
		_refresh_history_buttons()
	var pm := history_menu.get_popup()
	pm.clear()
	var first: int = max(history.steps.size() - 25, 0)
	for i in range(history.steps.size() - 1, first - 1, -1):
		pm.add_radio_check_item(_hist_text(history.steps[i].label), i)
		pm.set_item_checked(pm.get_item_index(i), i == history.index)


func _history_goto(i: int) -> void:
	hist_timer.stop()
	var step := history.go_to(i)
	if not step.is_empty():
		_history_apply(step, tr("HIST_BACK_TO") % _hist_text(step.label))


## Troca o projeto pelo estado do passo e reabre o editor no mesmo lugar, quando ele ainda existe.
func _history_apply(step: Dictionary, message: String) -> void:
	playing = false
	play_button.icon = Icons.tex("play")
	var here: String = _history_ctx().clip
	var old_project: String = Project.data.get("id", "")
	Project.data = step.data
	if Project.data.get("id", "") != old_project:
		tl_pps = 0.0
	var clips: Array = Project.data.get("sequence", {}).get("clips", [])
	var idx := -1
	for i in clips.size():
		if clips[i].get("id", "") == here:
			idx = i
	if idx < 0:
		# a cena em que eu estava não existe nesse ponto: volta para a que estava aberta lá
		for i in clips.size():
			if clips[i].get("id", "") == step.ctx.get("clip", ""):
				idx = i
		time = float(step.ctx.get("time", 0.0))
	sel_clip = idx
	if idx >= 0:
		Project.select_take(clips[idx].takeId)
	else:
		Project.select_take(Project.data.scenes[0].takes[0].id)
	_rebuild_all()
	save_timer.start()
	_refresh_history_buttons()
	if corrections != null and corrections.visible:
		corrections.reload()
	_toast(message)


## No computador (ou com teclado no tablet) o editor inteiro responde ao teclado. Os campos de
## texto ficam com as teclas enquanto têm o foco; aqui só chega o que ninguém usou.
func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or recorder.recording or exporting or (corrections != null and corrections.visible):
		return
	if _shortcut(event):
		get_viewport().set_input_as_handled()


static func is_pc() -> bool:
	return OS.has_feature("pc")


func _shortcut(event: InputEventKey) -> bool:
	var key := event.keycode
	var ctrl := event.is_command_or_control_pressed()
	var shift := event.shift_pressed
	# andar no tempo aceita tecla segurada; o resto vale só no primeiro toque
	if key in [KEY_LEFT, KEY_RIGHT] and not ctrl:
		_film_seek(clamp(_film_t() + (1.0 if shift else 0.1) * (1.0 if key == KEY_RIGHT else -1.0), 0.0, _seq_total()))
		return true
	if event.echo:
		return false
	if ctrl:
		match key:
			KEY_Z:
				if shift:
					_redo()
				else:
					_undo()
			KEY_Y:
				_redo()
			KEY_S:
				if shift:
					_save_copy()
				else:
					_toast(tr("SAVED") if _save_now() else tr("SAVE_FAILED"))
			KEY_O:
				_open_projects()
			KEY_D:
				if selected_id != "":
					_duplicate_selected()
			_:
				return false
		return true
	match key:
		KEY_SPACE:
			_toggle_play()
		KEY_DELETE, KEY_BACKSPACE:
			if selected_id == "":
				return false
			_delete_selected()
		KEY_W, KEY_E, KEY_R:
			var m: String = {KEY_W: "move", KEY_E: "rotate", KEY_R: "scale"}[key]
			if mode_buttons.has(m):
				mode_buttons[m].button_pressed = true
			_set_mode(m)
		KEY_K:
			if shift:
				_remove_key()
			else:
				_add_key()
		KEY_N:
			_open_notes()
		KEY_H:
			if selected_id == "":
				return false
			_toggle_hidden(selected_id)
		KEY_UP, KEY_COMMA:
			_jump_key(-1)
		KEY_DOWN, KEY_PERIOD:
			_jump_key(1)
		KEY_HOME:
			_film_seek(0.0)
		KEY_END:
			_film_seek(_seq_total())
		KEY_F:
			_frame(selected_id)
		KEY_C:
			_toggle_view()
			view_button.set_pressed_no_signal(view_camera)
		KEY_EQUAL, KEY_PLUS, KEY_KP_ADD:
			_tl_zoom_step(1.25)
		KEY_MINUS, KEY_KP_SUBTRACT:
			_tl_zoom_step(0.8)
		KEY_ESCAPE:
			_select("")
		KEY_F1:
			_open_help()
		KEY_F11:
			var w := get_window()
			w.mode = Window.MODE_WINDOWED if w.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
		_:
			return false
	return true


## Aviso curto no alto da área 3D, que some sozinho.
func _toast(text: String) -> void:
	toast_label.text = text
	toast_box.visible = true
	toast_box.modulate.a = 1.0
	toast_box.reset_size()
	if toast_tween:
		toast_tween.kill()
	toast_tween = create_tween()
	toast_tween.tween_interval(clamp(1.4 + text.length() * 0.04, 2.0, 5.0))   # textos longos ficam mais tempo
	toast_tween.tween_property(toast_box, "modulate:a", 0.0, 0.4)
	toast_tween.tween_callback(func(): toast_box.visible = false)


func _open_help() -> void:
	if help_panel == null:
		help_panel = PopupPanel.new()
		help_panel.wrap_controls = true
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 12)
		var head := HBoxContainer.new()
		var title := Label.new()
		title.text = tr("MENU_HELP")
		title.add_theme_font_size_override("font_size", 22)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(title)
		head.add_child(_ibtn("close", "", func(): help_panel.hide()))
		v.add_child(head)
		var topics := ["HELP_VIEW", "HELP_SELECT", "HELP_CAMERA", "HELP_UNDO", "HELP_TIMELINE", "HELP_LIST", "HELP_NOTES", "HELP_FILES"]
		if is_pc():
			topics = ["HELP_PC_MOUSE", "HELP_PC_KEYS", "HELP_PC_TIME", "HELP_CAMERA", "HELP_NOTES", "HELP_PC_FILES"]
		for key in topics:
			var l := Label.new()
			l.text = tr(key)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.custom_minimum_size = Vector2(580, 0)
			v.add_child(l)
		help_panel.add_child(v)
		add_child(help_panel)
	help_panel.popup_centered()


func _on_main_menu(id: int) -> void:
	match id:
		2:
			_toast(tr("SAVED") if _save_now() else tr("SAVE_FAILED"))
			return
		8:
			OS.shell_open(OS.get_user_data_dir())
			return
		9:
			_set_connector(not control.running())
			return
		10:
			_set_connector(true)
			OS.shell_open(_connector_file())
			return
		4:
			pip_enabled = not pip_enabled
			main_menu.set_item_checked(main_menu.get_item_index(4), pip_enabled)
			_apply_view()
			return
		5:
			_open_help()
			return
		6:
			_save_copy()
			return
		7:
			_open_projects()
			return
		11:
			_export_project()
			return
		12:
			_import_project()
			return
		0:
			_blank_project()
	_project_swapped()


## Projeto novo: só uma câmera, sem objetos.
func _blank_project() -> void:
	Project.new_project(tr("UNTITLED"))
	Project.current_take().duration = 5.0
	var cam := Project.add_element({"kind": "camera", "title": tr("CAMERA") + " A", "props": {"lens": 35.0}})
	_look(cam, Vector3(0, 1.6, 5), Vector3(0, 1, 0))
	Project.current_take().activeCameraId = cam.id


## Trocou de projeto: dá para voltar ao anterior com Desfazer.
func _project_swapped() -> void:
	selected_id = ""
	time = 0.0
	sel_clip = -1
	tl_pps = 0.0
	_rebuild_all()
	_changed()
	# entra no histórico já, com o nome certo (o mesmo projeto reaberto não é uma "alteração")
	hist_timer.stop()
	if history.commit(Project.data, _history_ctx(), ["HIST_PROJECT", String(Project.data.get("name", ""))]):
		_refresh_history_buttons()
	_toast(tr("PROJECT_REPLACED"))


# ---------------------------------------------------------------- arquivo de projeto

func _save_now() -> bool:
	DirAccess.make_dir_recursive_absolute(SAVE_PATH.get_base_dir())
	return Project.save_to(SAVE_PATH) == OK


## Grava o projeto inteiro (com os modelos importados) num arquivo .cenaria na pasta Projetos.
func _save_copy() -> String:
	_save_now()
	var name := "%s %s.%s" % [ProjectFile.safe_name(String(Project.data.get("name", ""))), ProjectFile.stamp(), ProjectFile.EXT]
	var path := ProjectFile.DIR + "/" + name
	var err := ProjectFile.pack(Project.data, path)
	_toast(tr("COPY_SAVED") % name if err == "" else tr("SAVE_FAILED"))
	return path if err == "" else ""


# Levar o projeto para outro aparelho: exportar grava o .cenaria onde a pessoa escolher (nuvem,
# pendrive, Downloads) e importar traz de qualquer lugar. No iPad o seletor de arquivos vem do
# plugin nativo; no Windows e no Android, do próprio Godot (no Android o caminho é um content://).

func _export_project() -> void:
	var local := _save_copy()
	if local == "":
		return
	if project_panel != null:
		project_panel.hide()
	var plugin := _file_plugin()
	if plugin != null:
		plugin.export_file(ProjectSettings.globalize_path(local))
		return
	_pick_file(tr("MENU_EXPORT"), true, local.get_file(), func(dest): _write_export(local, dest))


func _write_export(local: String, dest: String) -> bool:
	if not dest.begins_with("content://") and dest.get_extension().to_lower() != ProjectFile.EXT:
		dest += "." + ProjectFile.EXT
	var ok := ProjectFile.copy_file(local, dest)
	_toast(tr("EXPORT_DONE") if ok else tr("SAVE_FAILED"))
	return ok


func _import_project() -> void:
	if project_panel != null:
		project_panel.hide()
	var plugin := _file_plugin()
	if plugin != null:
		picking_video = false
		plugin.pick_file()
		return
	_pick_file(tr("MENU_IMPORT_PROJECT"), false, "", _import_project_file)


## Traz o arquivo para a pasta Projetos e abre. Se não for um projeto, nada muda e nada fica.
func _import_project_file(source: String) -> String:
	var r := ProjectFile.import_file(source)
	if r.error != "":
		_toast(tr("OPEN_FAILED") % r.error)
		return r.error
	var err := _open_project_file(r.path)
	if err != "":
		DirAccess.remove_absolute(r.path)
	return err


## O plugin nativo do iPad, quando existe (o Godot não tem seletor de arquivos do sistema no iOS).
func _file_plugin() -> Object:
	if not Engine.has_singleton("CenariaVideo"):
		return null
	var plugin := Engine.get_singleton("CenariaVideo")
	if not plugin.has_method("pick_file"):
		return null
	if not plugin.is_connected("file_picked", _on_file_picked):
		plugin.connect("file_picked", _on_file_picked)
		plugin.connect("file_exported", _on_file_exported)
	return plugin


func _on_file_picked(path: String) -> void:
	var video := picking_video
	picking_video = false
	if path != "":
		if video:
			await _import_video(path)
		else:
			_import_project_file(path)
		# é uma cópia temporária feita pelo sistema
		DirAccess.remove_absolute(path)


func _on_file_exported(ok: bool) -> void:
	if ok:
		_toast(tr("EXPORT_DONE"))


func _pick_file(title: String, save: bool, file_name: String, done: Callable, filter := "*.cenaria ; Cenaria") -> void:
	# no Android o filtro é por tipo MIME, e .cenaria não tem um: sem filtro, o arquivo aparece
	var filters := PackedStringArray() if OS.has_feature("android") else PackedStringArray([filter])
	if DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		DisplayServer.file_dialog_show(title, "", file_name, false,
			DisplayServer.FILE_DIALOG_MODE_SAVE_FILE if save else DisplayServer.FILE_DIALOG_MODE_OPEN_FILE, filters,
			func(ok: bool, paths: PackedStringArray, _f: int): if ok and not paths.is_empty(): done.call_deferred(paths[0]))
		return
	var fd := FileDialog.new()
	fd.title = title
	fd.file_mode = FileDialog.FILE_MODE_SAVE_FILE if save else FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.filters = filters
	fd.current_file = file_name
	fd.size = Vector2i(900, 650)
	fd.file_selected.connect(func(p): done.call(p); fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	add_child(fd)
	fd.popup_centered()


func _open_projects() -> void:
	if project_panel == null:
		project_panel = PopupPanel.new()
		project_panel.wrap_controls = true
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 10)
		var head := HBoxContainer.new()
		var title := Label.new()
		title.text = tr("MENU_OPEN")
		title.add_theme_font_size_override("font_size", 22)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(title)
		head.add_child(_ibtn("close", "", func(): project_panel.hide()))
		v.add_child(head)
		var where := Label.new()
		where.text = tr("PROJECTS_WHERE")
		where.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		where.custom_minimum_size = Vector2(600, 0)
		where.add_theme_color_override("font_color", Color("#9aa5b1"))
		v.add_child(where)
		var sc := ScrollContainer.new()
		sc.custom_minimum_size = Vector2(600, 380)
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		project_list = VBoxContainer.new()
		project_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		project_list.add_theme_constant_override("separation", 6)
		sc.add_child(project_list)
		v.add_child(sc)
		v.add_child(_ibtn("copy", tr("MENU_SAVE_COPY"), func(): _save_copy(); _fill_projects()))
		v.add_child(_ibtn("folder", tr("MENU_EXPORT"), _export_project))
		v.add_child(_ibtn("folder", tr("MENU_IMPORT_PROJECT"), _import_project))
		project_panel.add_child(v)
		add_child(project_panel)
	_fill_projects()
	project_panel.popup_centered()


func _fill_projects() -> void:
	for c in project_list.get_children():
		c.queue_free()
	var files := ProjectFile.list()
	if files.is_empty():
		var l := Label.new()
		l.text = tr("PROJECTS_EMPTY")
		project_list.add_child(l)
	for f in files:
		var when := Time.get_datetime_string_from_unix_time(int(f.modified) + Time.get_time_zone_from_system().bias * 60, true).left(16)
		var b := _ibtn("history" if f.auto else "folder", "%s\n%s%s" % [f.name, when, " · " + tr("PROJECT_AUTO") if f.auto else ""], _open_project_file.bind(f.path))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 60)
		project_list.add_child(b)


## Abre um arquivo de projeto no lugar do atual. O atual é salvo e copiado antes; se o arquivo
## não servir, nada muda.
func _open_project_file(path: String) -> String:
	var r := ProjectFile.unpack(path)
	if r.error == "":
		_save_now()
		ProjectFile.backup(SAVE_PATH)
		r.error = Project.load_json(r.json)
	if r.error != "":
		_toast(tr("OPEN_FAILED") % r.error)
		return r.error
	if project_panel != null:
		project_panel.hide()
	_project_swapped()
	return ""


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
	var rows := []
	var active: Dictionary = Project.active_camera()
	for el in Project.current_take().elements:
		# câmera que grava fica vermelha; losango amarelo no canto = elemento animado
		var recording_cam: bool = el.kind == "camera" and el.id == active.get("id", "")
		var animated: bool = not Project.keys_for(el.id).is_empty()
		rows.append({
			"id": el.id, "title": el.get("title", "?"),
			"icon": Icons.tex(KIND_ICON.get(el.kind, "box"), Icons.RED if recording_cam else Icons.DEFAULT_COLOR, animated),
			"locked": el.get("locked", false), "can_lock": el.kind in ["object", "character"],
			"can_hide": el.kind != "camera", "hidden": _is_hidden(el.id),
		})
	outliner.set_rows(rows, selected_id)


func _select(id: String) -> void:
	if view_camera and cam_pilot and id != Project.active_camera().get("id", ""):
		# escolheu outra coisa para mexer: os dedos voltam a mover os objetos e a câmera fica parada
		cam_pilot = false
		pilot_buttons.objects.set_pressed_no_signal(true)
		pilot_buttons.camera.set_pressed_no_signal(false)
		_update_hint()
		if id != "":
			_toast(tr("CAM_NOW_LOCKED"))
	selected_id = id
	world.show_selection(id)
	_sync_gizmos()
	outliner.select(id)
	_refresh_inspector()
	_refresh_timeline()


## Travar: o toque na cena não seleciona nem move o elemento (continua editável pela lista).
func _toggle_lock(id: String) -> void:
	var el := Project.find_element(id)
	if el.is_empty():
		return
	el.locked = not el.get("locked", false)
	world.nodes[id].set_meta("locked", el.locked)
	_refresh_outliner()
	if id == selected_id:
		_refresh_inspector()
	_changed()


## Escondidos na cena aberta. Fica na cena da linha do filme (não no elemento), porque duas cenas
## cortadas dividem os mesmos elementos.
func _hidden() -> Array:
	return _cur_clip().get("hidden", []) if sel_clip >= 0 and sel_clip < _clips().size() else []


func _is_hidden(id: String) -> bool:
	return _hidden().has(id)


## Esconde ou mostra um elemento só nesta cena. A animação, os comentários e a ficha continuam guardados.
func _toggle_hidden(id: String) -> void:
	var el := Project.find_element(id)
	if el.is_empty() or el.kind == "camera":
		return
	var list: Array = _hidden().duplicate()
	var hide_it := not list.has(id)
	if hide_it:
		list.append(id)
	else:
		list.erase(id)
	if list.is_empty():
		_cur_clip().erase("hidden")
	else:
		_cur_clip().hidden = list
	_apply_time()
	_refresh_outliner()
	if id == selected_id:
		_refresh_inspector()
	_changed()
	_toast(tr("HIDDEN_NOW" if hide_it else "SHOWN_NOW") % [el.get("title", ""), sel_clip + 1])


## A cena nova começa com os mesmos escondidos da cena de onde saiu.
static func _with_hidden(clip: Dictionary, from: Dictionary) -> Dictionary:
	if from.has("hidden"):
		clip.hidden = from.hidden.duplicate()
	return clip


## Leva a vista livre até o elemento (ou até a cena toda, sem seleção). Não mexe no filme.
func _frame(id: String) -> void:
	if view_camera:
		return
	var box := AABB()
	var first := true
	for eid in world.nodes:
		var n: Node3D = world.nodes[eid]
		# sem seleção, o cenário travado (mar, céu) não entra na conta de "a cena toda"
		if (id != "" and eid != id) or (id == "" and n.get_meta("locked", false)):
			continue
		var b := SceneWorld.world_aabb(n)
		box = b if first else box.merge(b)
		first = false
	if first:
		return
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(orbit, "pivot", box.get_center(), 0.3)
	tw.tween_property(orbit, "distance", clamp(box.size.length() * 1.3 + 1.2, 1.5, 80.0), 0.3)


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
	# a cópia leva a ficha do original (o que é e o que nunca mostrar)
	var sheet := _sheet(el.id)
	if not sheet.is_empty():
		_sheet(copy.id, true).merge(sheet.duplicate(true))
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
	elif not ai_panel.busy:
		ai_panel.claude_key_edit.text = Secrets.read("claude_key")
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
	_toast(tr("AI_ADDED") % title)
	_changed()


func _import_file(path: String) -> void:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		_toast(tr("IMPORT_FAILED") + ": " + path.get_file())
		return
	DirAccess.make_dir_recursive_absolute("user://assets")
	var dest := "user://assets/%s.%s" % [Project.uid(), path.get_extension().to_lower()]
	var f := FileAccess.open(dest, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
	var r := GltfLoader.load_file(ProjectSettings.globalize_path(dest))
	if r.error != "":
		_toast(r.error)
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
	_toast(tr("IMPORTED") % [count, path.get_file()])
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
	_notes_summary(el)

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
		lock.toggled.connect(func(on): el.locked = on; world.nodes[el.id].set_meta("locked", on); _refresh_outliner(); _changed())
		inspector.add_child(lock)
	if el.kind != "camera":
		var hide_check := CheckButton.new()
		hide_check.text = tr("HIDDEN_HERE")
		hide_check.button_pressed = _is_hidden(el.id)
		hide_check.toggled.connect(func(_on): _toggle_hidden.call_deferred(el.id))
		inspector.add_child(hide_check)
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
	if not view_camera:
		inspector.add_child(_btn(tr("LOOK_THROUGH"), func(): _make_active(el); view_camera = true; _apply_view(); _refresh_inspector()))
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
			_toast(tr("AUTO_KEY_CREATED") % [el.get("title", ""), time])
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
	Continuity.adopt(Project.data)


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
	var was_hidden := _hidden()
	sel_clip = i
	var c: Dictionary = _clips()[i]
	if c.takeId == Project.current_take_id and _hidden() != was_hidden:
		_refresh_outliner()
		_refresh_inspector()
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
		recorder.settle = Recorder.SETTLE_FRAMES
	world.set_gizmos_visible(false)
	var cam := Project.active_camera()
	if not cam.is_empty():
		world.cams[cam.id].current = true
	sel_clip = loc[0]
	time = loc[1]
	world.set_hidden(_hidden())
	world.apply_time(Project.current_take(), time)


func _on_record_menu(id: int) -> void:
	if id == FIX_MENU:
		_open_corrections()
		return
	if id >= ZIP_MENU:
		_export_zip(Shots.profiles()[id - ZIP_MENU])
		return
	_export("film" if id in [0, 2] else "scene", id >= 2)


## Grava o filme inteiro, cena após cena.
func _seq_export() -> void:
	_export("film", false)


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
	var clip := _with_hidden({"id": Project.uid(), "takeId": take.id, "in": 0.0, "out": float(take.duration), "continues": ""}, c)
	var follower := Continuity.linked(_clips(), sel_clip + 1)
	_clips().insert(i, clip)
	if where == "after":
		clip.continues = c.id
		if follower:
			_clips()[i + 1].continues = clip.id   # a seguinte passa a continuar da cena nova
	elif where == "before":
		if i > 0 and String(c.get("continues", "")) == String(_clips()[i - 1].id):
			clip.continues = _clips()[i - 1].id
		c.continues = clip.id
		c.erase("link")
	Project.select_take(take.id)
	sel_clip = i
	time = 0.0
	_film_changed()
	_toast(tr("SCENE_ADDED") % (i + 1))


func _scene_duplicate() -> void:
	var c := _cur_clip()
	var take := Project.duplicate_take(c.takeId)
	_clips().insert(sel_clip + 1, _with_hidden({"id": Project.uid(), "takeId": take.id, "in": c["in"], "out": c.out, "continues": ""}, c))
	sel_clip += 1
	time = float(c["in"])
	_film_changed()


func _scene_delete() -> void:
	var clips := _clips()
	if clips.size() <= 1:
		_toast(tr("SCENE_LAST"))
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
		_toast(tr("SEQ_SPLIT_HINT"))
		return
	var cut := snappedf(time, 0.01)
	var piece := _with_hidden({"id": Project.uid(), "takeId": c.takeId, "in": cut, "out": c.out, "continues": c.id}, c)
	if Continuity.linked(_clips(), sel_clip + 1):
		_clips()[sel_clip + 1].continues = piece.id
	_clips().insert(sel_clip + 1, piece)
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
	_clip_retime(_cur_clip(), float(_cur_clip()["in"]) + val)
	_tl_autofit()
	_scrub(time)
	_changed()


## Fim da cena, sem mexer na animação. Passar do fim do take estica o take.
func _clip_set_out(c: Dictionary, out: float) -> void:
	c.out = clamp(snappedf(out, 0.1), float(c["in"]) + 0.2, 120.0)
	var take := Project.find_take(c.takeId)
	take.duration = max(float(take.duration), float(c.out))


## Retrato dos tempos de uma cena antes de mudar a duração dela: os keyframes do take e as
## outras cenas que usam o mesmo take (pedaços de um corte).
func _retime_base(c: Dictionary) -> Dictionary:
	var take := Project.find_take(c.takeId)
	var tracks := []
	for tr_ in take.tracks:
		var ts := []
		for k in tr_["keys"]:
			ts.append(float(k.t))
		tracks.append(ts)
	var clips := []
	for o in _clips():
		if o.takeId == c.takeId:
			clips.append({"clip": o, "in": float(o["in"]), "out": float(o.out)})
	return {"in": float(c["in"]), "out": float(c.out), "duration": float(take.duration), "tracks": tracks, "clips": clips, "time": time}


## Encurtar ou esticar a cena leva os keyframes junto: a animação inteira continua cabendo nela,
## mais rápida ou mais lenta. `base` é o retrato tirado no começo do arrasto.
func _clip_retime(c: Dictionary, new_out: float, base := {}) -> void:
	if base.is_empty():
		base = _retime_base(c)
	var a: float = base["in"]
	var b: float = base.out
	var nb: float = clamp(snappedf(new_out, 0.1), a + 0.2, 120.0)
	var take := Project.find_take(c.takeId)
	for i in min(take.tracks.size(), base.tracks.size()):
		var keys: Array = take.tracks[i]["keys"]
		for j in min(keys.size(), base.tracks[i].size()):
			keys[j].t = snappedf(Anim.retime(base.tracks[i][j], a, b, nb), 0.01)
	var end := nb
	for o in base.clips:
		o.clip["in"] = snappedf(Anim.retime(o["in"], a, b, nb), 0.01)
		o.clip.out = snappedf(Anim.retime(o.out, a, b, nb), 0.01)
		end = max(end, float(o.clip.out))
	c["in"] = a
	c.out = nb
	take.duration = max(end, snappedf(Anim.retime(base.duration, a, b, nb), 0.01))
	time = clamp(Anim.retime(base.time, a, b, nb), a, nb)


func _refresh_timeline() -> void:
	_tl_autofit()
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


func _tl_pps_min() -> float:
	return max(_tl_area_w() * 0.25 / max(_seq_total(), 0.5), 1.5)


## Pixels por segundo. Fica fixo enquanto se edita: ao esticar uma cena, a borda acompanha o dedo
## em vez de a régua inteira encolher. Só muda por pinça, pelos botões de lupa ou ao ajustar.
func _tl_pps() -> float:
	if tl_pps <= 0.0:
		if tracks_view.size.x < 80.0:
			return 60.0   # ainda sem tamanho na tela
		# o filme inteiro em 80% da largura: sobra espaço à direita para esticar e criar cenas
		tl_pps = clamp(_tl_area_w() * 0.8 / max(_seq_total(), 0.5), _tl_pps_min(), TL_PPS_MAX)
		tl_scroll = 0.0
	return tl_pps


## Mostra o filme inteiro e volta a acompanhar o tamanho dele (até o próximo zoom manual).
func _tl_fit() -> void:
	tl_auto_fit = true
	tl_pps = 0.0
	_tl_pps()
	tracks_view.queue_redraw()


## Enquanto o usuário não deu zoom por conta própria, o filme continua cabendo na tela quando
## cresce ou encolhe. Nunca no meio de um arrasto: a escala só muda depois de soltar o dedo.
func _tl_autofit() -> void:
	if not tl_auto_fit or tl_mode != "" or not tl_touches.is_empty() or tracks_view.size.x < 80.0:
		return
	var ideal: float = clamp(_tl_area_w() * 0.8 / max(_seq_total(), 0.5), _tl_pps_min(), TL_PPS_MAX)
	if abs(ideal - tl_pps) > 0.5:
		tl_pps = ideal
		tl_scroll = 0.0


## Muda o zoom mantendo parado o tempo que está em anchor_x (o ponto entre os dedos).
func _tl_set_pps(v: float, anchor_x: float) -> void:
	tl_auto_fit = false
	var x: float = clamp(anchor_x, _tl_x0(), _tl_x0() + _tl_area_w()) - _tl_x0()
	var ft := tl_scroll + x / _tl_pps()
	tl_pps = clamp(v, _tl_pps_min(), TL_PPS_MAX)
	tl_scroll = ft - x / tl_pps
	_tl_clamp_scroll()
	tracks_view.queue_redraw()


func _tl_zoom_step(f: float) -> void:
	_tl_set_pps(_tl_pps() * f, _tl_fx(_film_t()))


func _tl_clamp_scroll() -> void:
	var visible_s := _tl_area_w() / _tl_pps()
	tl_scroll = clamp(tl_scroll, 0.0, max(_seq_total() - visible_s * 0.5, 0.0))


## x na tela de um tempo do filme, e o inverso.
func _tl_fx(ft: float) -> float:
	return _tl_x0() + (ft - tl_scroll) * _tl_pps()


func _tl_ft(x: float) -> float:
	return clamp(tl_scroll + (clamp(x, _tl_x0(), _tl_x0() + _tl_area_w()) - _tl_x0()) / _tl_pps(), 0.0, _seq_total())


## x de um tempo do take atual (para os keyframes da cena selecionada).
func _tl_x(t: float) -> float:
	return _tl_fx(_clip_start(sel_clip) + t - float(_cur_clip()["in"]))


## Mantém o cursor à vista: quando ele passa da borda, a linha do tempo "vira a página".
func _tl_follow() -> void:
	var visible_s := _tl_area_w() / _tl_pps()
	var ft := _film_t()
	if ft < tl_scroll or ft > tl_scroll + visible_s:
		tl_scroll = ft - visible_s * 0.1
	_tl_clamp_scroll()


## Bloco "+" logo depois da última cena: toque cria a próxima cena.
func _tl_plus_rect() -> Rect2:
	return Rect2(_tl_fx(_seq_total()) + 8.0, TL_RULER_H + 3.0, 50.0, TL_CLIP_H - 8.0)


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
	var total := _seq_total()
	var rows_y := TL_RULER_H + TL_CLIP_H
	c.draw_rect(Rect2(0, 0, w, c.size.y), Color("#1b1e24"))
	# régua em segundos do filme; depois do fim ela continua mais apagada (espaço livre para esticar)
	var step := 0.5
	for s in [0.5, 1.0, 2.0, 5.0, 10.0, 30.0, 60.0]:
		step = s
		if s * pps >= 56.0:
			break
	var t: float = floor(tl_scroll / step) * step
	var t_end := tl_scroll + _tl_area_w() / pps
	while t <= t_end + 0.001:
		var x := _tl_fx(t)
		var a := 1.0 if t <= total + 0.001 else 0.45
		c.draw_line(Vector2(x, TL_RULER_H - 9), Vector2(x, TL_RULER_H), Color(1, 1, 1, 0.3 * a), 1)
		c.draw_string(font, Vector2(x + 4, 15), ("%ds" % int(t)) if step >= 1.0 else ("%.1fs" % t), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.5 * a))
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
		if Continuity.linked(clips, i):
			# elo sobre a divisa: esta cena continua a anterior sem corte
			var at := Vector2(_tl_fx(acc), TL_RULER_H + 3 + (TL_CLIP_H - 8) * 0.5)
			c.draw_circle(at, 5.0, Color("#1b1e24"))
			c.draw_circle(at, 3.0, Color("#7ee0a1"))
		acc += d
	# bloco "+": nova cena no fim do filme
	var plus := _tl_plus_rect()
	var pb := StyleBoxFlat.new()
	pb.bg_color = Color(1, 1, 1, 0.06)
	pb.set_corner_radius_all(7)
	pb.set_border_width_all(1)
	pb.border_color = Color(1, 1, 1, 0.3)
	c.draw_style_box(pb, plus)
	var pc := plus.get_center()
	c.draw_line(pc - Vector2(9, 0), pc + Vector2(9, 0), Color(1, 1, 1, 0.8), 2.5)
	c.draw_line(pc - Vector2(0, 9), pc + Vector2(0, 9), Color(1, 1, 1, 0.8), 2.5)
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
			var noted: bool = Direction.note_of(k) != ""
			var pts := PackedVector2Array([Vector2(x, mid - r), Vector2(x + r, mid), Vector2(x, mid + r), Vector2(x - r, mid)])
			c.draw_colored_polygon(pts, Color.WHITE if here else (NOTE_COLOR if noted else Color("#ffd166")))
			if noted:
				# azul = tem comentário; o contorno continua visível com o cursor em cima
				pts.append(pts[0])
				c.draw_polyline(pts, NOTE_COLOR, 2.0)
				c.draw_circle(Vector2(x, mid - r - 3.5), 2.2, NOTE_COLOR)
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
	# barra de rolagem: que trecho do filme está à vista
	var visible_s := _tl_area_w() / pps
	if visible_s < total or tl_scroll > 0.0:
		var span: float = max(total, tl_scroll + visible_s)
		c.draw_rect(Rect2(_tl_x0() + _tl_area_w() * tl_scroll / span, c.size.y - 3, _tl_area_w() * min(visible_s / span, 1.0), 3), Color(1, 1, 1, 0.3))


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


## Toques na linha do tempo. Um dedo: cursor, cena, bordas e keyframes. Dois dedos: zoom (pinça)
## e rolagem; toque rápido de 2 dedos desfaz e de 3 refaz, como na área 3D.
func _on_tl_input(event: InputEvent) -> void:
	if recorder.recording:
		return
	var now := Time.get_ticks_msec()
	if event is InputEventScreenTouch:
		last_touch_ms = now
		if event.pressed:
			if tl_touches.is_empty():
				tl_touch_ms = now
				tl_any_moved = false
				tl_max_touches = 0
			tl_touches[event.index] = event.position
			tl_max_touches = max(tl_max_touches, tl_touches.size())
			if tl_touches.size() == 1:
				_tl_press(event.position)
			elif tl_touches.size() == 2:
				# chegou o segundo dedo: larga o gesto de um dedo (nada mudou ainda) e passa a zoom/rolagem
				tl_mode = ""
				tl_drop = -1
				tl_key = {}
				var pts := tl_touches.values()
				tl_p_active = false
				tl_p_cx0 = (pts[0].x + pts[1].x) * 0.5
				tl_p_dist0 = pts[0].distance_to(pts[1])
		else:
			tl_touches.erase(event.index)
			if event.canceled:
				tl_any_moved = true   # o sistema interrompeu o toque: não vale como toque nem como desfazer
				tl_started = true
			if tl_touches.is_empty():
				if tl_max_touches == 1:
					_tl_release(event.position)
				elif not tl_any_moved and now - tl_touch_ms < 350:
					if tl_max_touches == 2:
						_undo()
					elif tl_max_touches == 3:
						_redo()
				tl_mode = ""
				tracks_view.queue_redraw()
				_history_gesture_end()
	elif event is InputEventScreenDrag:
		last_touch_ms = now
		tl_touches[event.index] = event.position
		if tl_touches.size() >= 2:
			_tl_pinch()
		elif tl_max_touches == 1:
			_tl_drag(event.position)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_tl_set_pps(_tl_pps() * 1.15, event.position.x)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_tl_set_pps(_tl_pps() / 1.15, event.position.x)
	elif event is InputEventMagnifyGesture:
		_tl_set_pps(_tl_pps() * event.factor, event.position.x)
	elif event is InputEventPanGesture:
		tl_scroll += event.delta.x * 12.0 / _tl_pps()
		_tl_clamp_scroll()
		tracks_view.queue_redraw()


## Dois dedos: abrir aproxima, fechar afasta, e os dois juntos para o lado rolam. O tempo que
## estava entre os dedos continua entre os dedos.
func _tl_pinch() -> void:
	var pts := tl_touches.values()
	var cx: float = (pts[0].x + pts[1].x) * 0.5
	var dist: float = max(pts[0].distance_to(pts[1]), 1.0)
	if not tl_p_active:
		if abs(cx - tl_p_cx0) < 8.0 and abs(dist - tl_p_dist0) < 8.0:
			return
		tl_p_active = true
		tl_any_moved = true
		tl_auto_fit = false
		tl_p_cx = cx
		tl_p_dist = dist
		return
	var x0 := _tl_x0()
	var anchor := tl_scroll + (tl_p_cx - x0) / _tl_pps()
	tl_pps = clamp(_tl_pps() * dist / tl_p_dist, _tl_pps_min(), TL_PPS_MAX)
	tl_scroll = anchor - (cx - x0) / tl_pps
	_tl_clamp_scroll()
	tl_p_cx = cx
	tl_p_dist = dist
	tracks_view.queue_redraw()


## Dedo encostou: só decide o que ele pegou. Nada muda até arrastar ou soltar, para que o começo
## de uma pinça (um dedo chega antes do outro) não mova o cursor nem apare a cena.
func _tl_press(pos: Vector2) -> void:
	tl_key = {}
	tl_mode = ""
	tl_moved = false
	tl_started = false
	tl_drop = -1
	tl_press_x = pos.x
	tl_press_pos = pos
	var rows_y := TL_RULER_H + TL_CLIP_H
	var rows := _track_rows()
	var row := int(floor((pos.y - rows_y) / TL_ROW_H)) if pos.y >= rows_y else -1
	tl_row_id = rows[row].id if row >= 0 and row < rows.size() else ""
	if pos.x < _tl_x0() - 4:
		tl_mode = "label"
	elif pos.y < TL_RULER_H:
		tl_mode = "scrub"
	elif pos.y < rows_y:
		var xs := _tl_fx(_clip_start(sel_clip))
		var xe := xs + _clip_len(_cur_clip()) * _tl_pps()
		var grab: float = min(22.0, (xe - xs) * 0.35)
		if _tl_plus_rect().has_point(pos):
			tl_mode = "add"
		elif pos.x >= xe - grab and pos.x <= xe + 14:
			tl_mode = "trim_r"
		elif pos.x >= xs - 14 and pos.x <= xs + grab:
			tl_mode = "trim_l"
		else:
			tl_press_clip = _clip_at(pos.x)
			tl_mode = "clip" if tl_press_clip >= 0 else "scrub"
	else:
		tl_mode = "scrub"
		if tl_row_id != "":
			var cur := _cur_clip()
			for k in Project.keys_for(tl_row_id):
				if abs(_tl_x(float(k.t)) - pos.x) < 16.0 and float(k.t) >= float(cur["in"]) - 0.001 and float(k.t) <= float(cur.out) + 0.001:
					tl_key = k
					tl_mode = "key"


func _tl_drag(pos: Vector2) -> void:
	if not tl_mode in ["scrub", "key", "trim_l", "trim_r", "clip"]:
		return
	if not tl_started:
		if pos.distance_to(tl_press_pos) < 6.0:
			return
		tl_started = true
		tl_any_moved = true
		tl_trim0 = _cur_clip().duplicate()
		tl_retime0 = _retime_base(_cur_clip())
		if tl_row_id != "" and tl_row_id != selected_id:
			_select(tl_row_id)
	var c := _cur_clip()
	var d: float = (pos.x - tl_press_x) / _tl_pps()
	match tl_mode:
		"scrub":
			_film_seek(_tl_ft(pos.x))
		"key":
			# arrastar o losango muda o tempo do keyframe, sem sair da cena
			var t: float = clamp(snappedf(float(c["in"]) + _tl_ft(pos.x) - _clip_start(sel_clip), 0.05), float(c["in"]), float(c.out))
			tl_key.t = t
			Project.keys_for(tl_row_id).sort_custom(func(a, b): return float(a.t) < float(b.t))
			_scrub(t)
		"trim_r":
			_clip_retime(c, float(tl_trim0.out) + d, tl_retime0)
			_scrub(time)
			_refresh_timeline()
		"trim_l":
			# a borda da esquerda também muda só o tamanho: puxar para dentro encurta
			_clip_retime(c, float(tl_trim0.out) - d, tl_retime0)
			_scrub(time)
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
	if not tl_started:
		# foi um toque, sem arrastar
		match m:
			"add":
				_scene_add_end()
			"label":
				if tl_row_id != "":
					_select(tl_row_id)
			"key":
				if tl_row_id != selected_id:
					_select(tl_row_id)
				_set_time(float(tl_key.t))
			"scrub", "clip", "trim_l", "trim_r":
				var now := Time.get_ticks_msec()
				if tl_press_pos.y < TL_RULER_H and now - tl_last_tap_ms < 400:
					_tl_fit()   # toque duplo na régua: o filme inteiro
				tl_last_tap_ms = now
				if tl_row_id != "" and tl_row_id != selected_id:
					_select(tl_row_id)
				_film_seek(_tl_ft(pos.x))
	elif m == "clip":
		if tl_moved and tl_drop >= 0:
			_clip_move_to(tl_press_clip, tl_drop)
		else:
			_film_seek(_tl_ft(pos.x))
	elif m in ["trim_l", "trim_r", "key"]:
		_changed()
	tl_drop = -1
	tl_key = {}
	_tl_follow()
	_refresh_timeline()
	_refresh_inspector()


## Cena nova no fim do filme, continuando de onde a última termina.
func _scene_add_end() -> void:
	var last := _clips().size() - 1
	if sel_clip != last:
		_enter_clip(last)
	time = float(_cur_clip().out)
	_scene_add("after")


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
	world.set_hidden(_hidden())
	world.apply_time(Project.current_take(), time)
	world.show_selection(selected_id)
	_refresh_caption()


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
		if nav_zoom_dir != 0:
			_zoom(pow(3.0, delta * nav_zoom_dir))   # segurar − ou +: a distância triplica (ou cai a um terço) por segundo
		editor_camera.global_transform = orbit.xform()
	else:
		nav_zoom_dir = 0
	if pip_box.visible:
		var src: Camera3D = world.cams.get(Project.active_camera().get("id", ""))
		if src != null:
			pip_cam.global_transform = src.global_transform
			pip_cam.fov = src.fov
	overlay.queue_redraw()


# ---------------------------------------------------------------- vista

func _set_mode(m: String) -> void:
	mode = m
	_update_hint()


func _toggle_view() -> void:
	view_camera = not view_camera
	cam_pilot = false
	_apply_view()
	_refresh_inspector()


func _apply_view() -> void:
	if recorder and recorder.recording:
		return
	var cam_el := Project.active_camera()
	if view_camera and cam_el.is_empty():
		view_camera = false
		_toast(tr("NO_CAMERA"))
	if not view_camera:
		cam_pilot = false
	view_button.set_pressed_no_signal(view_camera)
	var area_size: Vector2 = aspect_box.size
	var r := Recorder.output_size(aspect, 1080)
	var ratio := float(r.x) / r.y
	if view_camera:
		aspect_box.ratio = ratio
		world.cams[cam_el.id].current = true
		_pilot_sync()
	else:
		aspect_box.ratio = area_size.x / max(area_size.y, 1.0)
		editor_camera.current = true
	_sync_gizmos()
	corner_box.visible = not view_camera
	pilot_bar.visible = view_camera
	pilot_buttons.objects.set_pressed_no_signal(not cam_pilot)
	pilot_buttons.camera.set_pressed_no_signal(cam_pilot)
	# monitor: o que a câmera que grava vê, enquanto se trabalha na vista livre
	var show_pip := pip_enabled and not view_camera and not cam_el.is_empty()
	pip_box.visible = show_pip
	pip_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if show_pip else SubViewport.UPDATE_DISABLED
	if show_pip:
		var w := 288.0 if ratio >= 1.0 else 250.0 * ratio
		pip_view.custom_minimum_size = Vector2(w, w / ratio)
		pip_viewport.size = Vector2i(int(w * 2.0), int(w / ratio * 2.0))
		pip_label.text = "%s · %s" % [cam_el.get("title", ""), tr("PIP_TAP")]
		pip_box.reset_size()
	# a dica quebra de linha antes de passar por baixo do monitor
	var hint_w: float = max(aspect_box.size.x - (pip_view.custom_minimum_size.x + 52.0 if show_pip else 28.0), 220.0)
	hint_label.custom_minimum_size = Vector2(hint_w, 0)
	hint_label.size = Vector2(hint_w, 0)
	_update_hint()


## Auxiliares de edição: na vista livre aparecem todos; de dentro da câmera só a caixa do
## selecionado (e nem ela, se o selecionado é a própria câmera por onde se olha).
func _sync_gizmos() -> void:
	if view_camera:
		world.set_gizmos_visible(false, selected_id != "" and selected_id != Project.active_camera().get("id", ""))
	else:
		world.set_gizmos_visible(true)


func _pip_off() -> void:
	pip_box.visible = false
	pip_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


## Parte de onde a câmera está agora. Ela pode ter andado com o tempo desde o último gesto;
## sem isso, o gesto seguinte levaria a câmera de volta para onde ela estava antes.
func _pilot_sync() -> void:
	var cam := Project.active_camera()
	if not cam.is_empty() and world.nodes.has(cam.id):
		pilot.from_xform(world.nodes[cam.id].global_transform, 3.0)


## Na vista da câmera: os dedos movem a câmera (true) ou os objetos, com a câmera parada (false).
func _set_pilot(on: bool) -> void:
	cam_pilot = on and view_camera
	pilot_buttons.objects.set_pressed_no_signal(not cam_pilot)
	pilot_buttons.camera.set_pressed_no_signal(cam_pilot)
	if cam_pilot:
		var cam := Project.active_camera()
		if selected_id != cam.id:
			_select(cam.id)
		_pilot_sync()
	_sync_gizmos()
	_update_hint()


func _on_pip_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		view_camera = true
		cam_pilot = false
		_apply_view()
		_refresh_inspector()


func _update_hint() -> void:
	if view_camera:
		hint_label.text = tr("HINT_PILOT") if cam_pilot else tr("HINT_CAMERA")
	else:
		hint_label.text = tr("HINT_FREE_PC" if is_pc() else "HINT_FREE") + " · " + tr("HINT_MODE_" + mode.to_upper())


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
	_toast(tr("CAMERA_PLACED") % el.title)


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


## Toques na área 3D.
## Um dedo: gira a vista livre, ou move o selecionado se o arrasto começa nele ou numa seta/anel.
## Dois dedos: arrastam e aproximam (abrir os dedos sempre aproxima).
## Toque rápido: 1 dedo seleciona, 2 dedos desfazem, 3 dedos refazem.
## Na vista da câmera, a câmera só anda com os dedos quando "Os dedos movem: Câmera" está ligado.
func _on_viewport_input(event: InputEvent) -> void:
	if recorder.recording:
		return
	var now := Time.get_ticks_msec()
	if event is InputEventScreenTouch:
		last_touch_ms = now
		if event.pressed:
			if touches.is_empty():
				touch_start_ms = now
				moved = false
				max_touches = 0
				two_active = false
			touches[event.index] = event.position
			touch_origin[event.index] = event.position
			max_touches = max(max_touches, touches.size())
			if touches.size() == 1:
				drag_index = event.index
				_begin_one(event.position)
			elif gesture in ["axis", "object"] and moved:
				pass   # outro dedo encostou no meio de um arrasto: o arrasto continua
			elif touches.size() == 2:
				gesture = "two"
				active_axis = -1
				_two_reset()
			else:
				gesture = "idle"
		else:
			touches.erase(event.index)
			touch_origin.erase(event.index)
			if event.canceled:
				moved = true   # o sistema interrompeu o toque: não vale como toque nem como desfazer
			if touches.is_empty():
				var was := gesture
				gesture = ""
				active_axis = -1
				if not moved and now - touch_start_ms < 350:
					match max_touches:
						1:
							_tap(event.position)
						2:
							_undo()
						3:
							_redo()
				elif was in ["object", "axis"] or (view_camera and cam_pilot):
					_refresh_inspector()
				_history_gesture_end()
			elif gesture == "two":
				gesture = "idle"   # sobrou um dedo: espera soltar, para a vista não dar um salto
	elif event is InputEventScreenDrag:
		last_touch_ms = now
		var last: Vector2 = touches.get(event.index, event.position)
		touches[event.index] = event.position
		if event.position.distance_to(touch_origin.get(event.index, event.position)) > 10.0:
			moved = true
		if gesture == "two":
			if touches.size() >= 2:
				_two_drag()
		elif not moved or event.index != drag_index:
			pass
		elif gesture == "axis":
			_drag_axis(last, event.position)
		elif gesture == "object":
			_drag_object(last, event.position)
		elif gesture == "nav":
			if (nav_pan or Input.is_key_pressed(KEY_SHIFT)) and not view_camera:
				_pan(event.position - last)   # "Mover a vista" ligado (ou Shift no teclado): desliza a vista
			else:
				_orbit(event.position - last)
		elif gesture == "idle" and max_touches == 1:
			_locked_hint()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_pilot_sync()
			_zoom(0.9, event.position)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_pilot_sync()
			_zoom(1.1, event.position)
	elif event is InputEventMouseMotion:
		if event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			_pilot_sync()
		# o botão esquerdo já gira (é o "um dedo"); o direito e o do meio deslizam a vista
		if event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			_pan(event.relative)
	elif event is InputEventMagnifyGesture:
		_pilot_sync()
		_zoom(1.0 / event.factor, event.position)
	elif event is InputEventPanGesture:
		_pilot_sync()
		_pan(-event.delta * 6.0)


## Primeiro dedo encostou: decide o que ele pegou.
func _begin_one(p: Vector2) -> void:
	touch_start = p
	gesture = "nav"
	active_axis = -1
	if view_camera:
		if cam_pilot:
			_pilot_sync()
			return
		gesture = "idle"   # câmera parada: arrastar no vazio não faz nada
	var el := Project.find_element(selected_id)
	if el.is_empty() or not world.nodes.has(selected_id) or el.get("locked", false) or selected_id == _pick_skip():
		return
	var h := _gizmo_pick(p)
	if h >= 0:
		gesture = "axis"
		active_axis = h
		return
	# Na vista livre o arrasto só pega o selecionado se ele é o que está na frente (senão gira a vista).
	# De dentro da câmera não há vista para girar: basta o dedo estar sobre o selecionado.
	var r := _ray(p)
	var grabbed: bool = world.hits(selected_id, r[0], r[1]) if view_camera else world.pick(r[0], r[1], true) == selected_id
	if grabbed:
		gesture = "object"
		var node: Node3D = world.nodes[selected_id]
		drag_plane_y = node.global_position.y
		drag_last_hit = _ground_hit(p, drag_plane_y)


## De dentro da câmera, a própria câmera não pode ser "pega" pelo toque (estamos dentro dela).
func _pick_skip() -> String:
	return Project.active_camera().get("id", "") if view_camera else ""


func _tap(p: Vector2) -> void:
	if view_camera and cam_pilot:
		return
	# toque num ponto do caminho leva o tempo para aquele keyframe
	var target := _key_target()
	if not target.is_empty() and target.id != _pick_skip():
		var cam := sub_viewport.get_camera_3d()
		for k in Project.keys_for(target.id):
			var wp := Anim.v3(k.get("pos", target.get("pos", [0, 0, 0])))
			if not cam.is_position_behind(wp) and _to_screen(wp).distance_to(p) < 22.0:
				_set_time(float(k.t))
				return
	var r := _ray(p)
	_select(world.pick(r[0], r[1], not view_camera, _pick_skip()))


## Arrastou no vazio com a câmera parada: avisa onde se liga o movimento da câmera.
func _locked_hint() -> void:
	var now := Time.get_ticks_msec()
	if now - lock_hint_ms < 2500:
		return
	lock_hint_ms = now
	_toast(tr("CAM_LOCKED_TIP"))
	pilot_bar.pivot_offset = pilot_bar.size * 0.5
	var tw := create_tween()
	tw.tween_property(pilot_bar, "scale", Vector2(1.12, 1.12), 0.12)
	tw.tween_property(pilot_bar, "scale", Vector2.ONE, 0.18)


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
	if recorder.recording:
		return
	var cam := sub_viewport.get_camera_3d()
	if cam == null:
		return
	var through := _pick_skip()   # a câmera por onde se olha (vazio na vista livre)
	if view_camera and cam_pilot:
		# moldura laranja: os dedos estão movendo a câmera
		var fr := vp_container.get_global_rect()
		var fo: Vector2 = overlay.get_global_transform().affine_inverse() * fr.position
		overlay.draw_rect(Rect2(fo, fr.size).grow(-2.0), ACCENT, false, 4.0)
	# caminhos: o do elemento em foco (amarelo, com os pontos) e, na vista livre, os das câmeras (azul)
	var target := _key_target()
	for el in Project.current_take().elements:
		var keys := Project.keys_for(el.id)
		var is_target: bool = el.id == target.get("id", "")
		if keys.size() < 2 or el.id == through or (_is_hidden(el.id) and not is_target) or not (is_target or (el.kind == "camera" and not view_camera)):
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
	# setas de eixo (mover) ou anéis (girar) no selecionado; travado não tem alça
	var node: Node3D = world.nodes.get(selected_id)
	if node == null or selected_id == through or not mode in ["move", "rotate"] or cam.is_position_behind(node.global_position):
		return
	if Project.find_element(selected_id).get("locked", false):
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
			# perto do horizonte o chão "foge" (um dedo de tela vira dezenas de metros): ignora
			if hit != null and hit.distance_to(sub_viewport.get_camera_3d().global_position) > 120.0:
				hit = null
			if hit != null and drag_last_hit != null:
				var delta: Vector3 = hit - drag_last_hit
				_commit(el, {"pos": v.pos + Vector3(delta.x, 0, delta.z)}, false)
			drag_last_hit = hit
		"rotate":
			_commit(el, {"rot": v.rot + Vector3(0, -d.x * 0.5, 0)}, false)
		"scale":
			_commit(el, {"scale": v.scale * clamp(1.0 - d.y * 0.006, 0.5, 1.5)}, false)


func _two_reset() -> void:
	var pts := touches.values()
	two_start_center = (pts[0] + pts[1]) * 0.5
	two_start_dist = pts[0].distance_to(pts[1])
	two_last_center = two_start_center
	two_last_dist = two_start_dist
	_pilot_sync()


func _two_drag() -> void:
	var pts := touches.values()
	var center: Vector2 = (pts[0] + pts[1]) * 0.5
	var dist: float = pts[0].distance_to(pts[1])
	if not two_active:
		# só começa depois de um mínimo de movimento, para o toque de 2 dedos (desfazer) não mexer em nada
		if center.distance_to(two_start_center) < 8.0 and abs(dist - two_start_dist) < 8.0:
			return
		two_active = true
		two_last_center = center
		two_last_dist = dist
		return
	_pan(center - two_last_center)
	if two_last_dist > 10 and dist > 10:
		_zoom(two_last_dist / dist, center)
	two_last_center = center
	two_last_dist = dist


func _orbit(d: Vector2) -> void:
	if not view_camera:
		orbit.orbit(d.x, d.y)
	elif cam_pilot:
		pilot.look(d.x, d.y)
		_pilot_commit()


func _pan(d: Vector2) -> void:
	if not view_camera:
		orbit.pan(d.x, d.y)
	elif cam_pilot:
		pilot.pan(d.x, d.y)
		_pilot_commit()
	else:
		_locked_hint()


## Ponto do mundo para onde o zoom da vista livre vai: o chão sob o ponto da tela, quando ele
## está à frente e a uma distância razoável; senão, o plano do pivô, de frente para a vista.
func _zoom_target(p: Vector2) -> Vector3:
	var r := _ray(p)
	var hit = Plane(Vector3.UP, 0.0).intersects_ray(r[0], r[1])
	if hit != null and r[0].distance_to(hit) < orbit.distance * 4.0 + 20.0:
		return hit
	var facing := Plane(orbit.xform().basis.z, orbit.pivot)
	hit = facing.intersects_ray(r[0], r[1])
	return hit if hit != null else orbit.pivot


## f < 1 aproxima (dedos abrindo), f > 1 afasta, nas duas vistas.
## Na vista livre o zoom vai para o ponto `at` da tela (entre os dedos ou sob o ponteiro).
func _zoom(f: float, at = null) -> void:
	if not view_camera:
		orbit.zoom_at(f, _zoom_target(at if at != null else touch_layer.size * 0.5))
	elif cam_pilot:
		pilot.dolly((1.0 - f) * 3.0)
		_pilot_commit()
	else:
		_locked_hint()


## Na vista da câmera, os gestos movem a própria câmera da cena (com auto-key se ela tiver chaves).
func _pilot_commit() -> void:
	var el := Project.active_camera()
	if el.is_empty():
		return
	var t := pilot.xform()
	_commit(el, {"pos": t.origin, "rot": t.basis.get_euler() * 180.0 / PI}, false)


# ---------------------------------------------------------------- gravação

func _start_recording() -> void:
	_export("scene", false)


# ---------------------------------------------------------------- anotações para a IA
#
# O diretor escreve em quatro lugares: no keyframe (o que acontece naquele instante), na ficha do
# elemento (o que ele é e o que nunca mostrar, para o filme inteiro), na cena (o que acontece nela)
# e nas regras do filme. Tudo isso sai junto com o vídeo, no roteiro de direção.

## Ficha do elemento, válida no filme inteiro: {"desc", "never"}. Fica no projeto, pelo id.
func _sheet(id: String, create := false) -> Dictionary:
	var cast: Dictionary = Project.data.get("cast", {})
	if not cast.has(id):
		if not create:
			return {}
		cast[id] = {}
		Project.data.cast = cast
	return cast[id]


## O keyframe do elemento no instante em que o cursor está, ou {} se não houver.
func _key_here(el: Dictionary) -> Dictionary:
	var keys := Project.keys_for(el.id)
	var i := Anim.key_at(keys, time)
	return keys[i] if i >= 0 else {}


func _notes_summary(el: Dictionary) -> void:
	var b := _ibtn("note", tr("NOTES_TITLE"), _open_notes, false, Icons.BLUE)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	inspector.add_child(b)
	var sheet := _sheet(el.id)
	var lines := PackedStringArray()
	var here := Direction.note_of(_key_here(el))
	if here != "":
		lines.append("%s: %s" % [tr("NOTE_HERE"), here])
	if String(sheet.get("desc", "")).strip_edges() != "":
		lines.append(String(sheet.desc).strip_edges())
	var never := Direction.to_list(sheet.get("never", ""))
	if not never.is_empty():
		lines.append("%s: %s" % [tr("NOTE_NEVER_TITLE"), "; ".join(PackedStringArray(never))])
	var commented := Project.keys_for(el.id).filter(func(k): return Direction.note_of(k) != "").size()
	if commented > 0:
		lines.append(tr("NOTES_COUNT") % commented)
	var info := Label.new()
	info.text = "\n".join(lines) if not lines.is_empty() else tr("NOTES_NONE")
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.max_lines_visible = 7
	info.add_theme_font_size_override("font_size", 14)
	info.add_theme_color_override("font_color", NOTE_COLOR if not lines.is_empty() else Color(1, 1, 1, 0.5))
	inspector.add_child(info)


## Abre as anotações do selecionado (ou da câmera que grava) no instante em que o cursor está.
func _open_notes() -> void:
	var el := _key_target()
	if el.is_empty():
		_toast(tr("NO_CAMERA"))
		return
	if notes_panel == null:
		notes_panel = NotesPanel.new()
		notes_panel.theme = theme
		add_child(notes_panel)
		notes_panel.text_edited.connect(_notes_edited)
		notes_panel.make_key.connect(_notes_make_key)
		notes_panel.add_ref.connect(_open_ref)
		notes_panel.clear_refs.connect(_clear_refs)
		notes_panel.popup_hide.connect(_notes_closed)
	notes_el_id = el.id
	_fill_notes()
	# no alto da tela, para o teclado do iPad não cobrir os campos
	notes_panel.popup(Rect2i(int(size.x * 0.5) - 330, 24, 660, 0))
	notes_panel.reset_size()
	notes_panel.focus_first()


func _fill_notes() -> void:
	var el := Project.find_element(notes_el_id)
	var key := _key_here(el)
	var sheet := _sheet(el.id)
	notes_panel.open_for(String(el.get("title", "")), "%.1f s" % _film_t(), not key.is_empty(), String(key.get("note", "")),
		String(sheet.get("desc", "")), String(sheet.get("never", "")), el.kind in Direction.SEEN)
	notes_panel.set_refs(sheet.get("refs", []).size())


## Imagem de referência do elemento (a aparência do personagem): vai no ZIP para a IA.
func _open_ref() -> void:
	var id := notes_el_id
	notes_panel.hide()
	var filters := PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; " + tr("REF_ADD")])
	if DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		DisplayServer.file_dialog_show(tr("REF_ADD"), "", "", false, DisplayServer.FILE_DIALOG_MODE_OPEN_FILE, filters,
			func(ok: bool, paths: PackedStringArray, _f: int): if ok and not paths.is_empty(): _add_ref(id, paths[0]))
		return
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.filters = filters
	fd.size = Vector2i(900, 650)
	fd.file_selected.connect(func(p): _add_ref(id, p); fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	add_child(fd)
	fd.popup_centered()


func _add_ref(id: String, path: String) -> void:
	var bytes := FileAccess.get_file_as_bytes(path)
	var ext := path.get_extension().to_lower()
	if bytes.is_empty() or not ext in ProjectFile.REF_EXT or Project.find_element(id).is_empty():
		_toast(tr("IMPORT_FAILED") + ": " + path.get_file())
		return
	DirAccess.make_dir_recursive_absolute(ProjectFile.REF_DIR)
	var name := "%s.%s" % [Project.uid(), ext]
	var f := FileAccess.open(ProjectFile.REF_DIR + "/" + name, FileAccess.WRITE)
	if f == null:
		_toast(tr("SAVE_FAILED"))
		return
	f.store_buffer(bytes)
	f.close()
	var sheet := _sheet(id, true)
	sheet.refs = sheet.get("refs", []) + [name]
	_toast(tr("REF_ADDED"))
	_changed()


## Tira as referências da ficha. Os arquivos ficam no aparelho (Desfazer traz de volta).
func _clear_refs() -> void:
	var sheet := _sheet(notes_el_id)
	sheet.erase("refs")
	notes_panel.set_refs(0)
	_changed()


## Comentar um instante sem keyframe: cria o keyframe ali, com o elemento como está, e abre o campo.
func _notes_make_key() -> void:
	_select(notes_el_id)
	_add_key()
	_fill_notes()
	notes_panel.reset_size()
	notes_panel.focus_first()


func _notes_edited(field: String, text: String) -> void:
	var el := Project.find_element(notes_el_id)
	if el.is_empty():
		return
	if field == "note":
		var key := _key_here(el)
		if key.is_empty():
			return
		if text.strip_edges() == "":
			key.erase("note")
		else:
			key.note = text
		tracks_view.queue_redraw()
		_refresh_caption()
	else:
		var sheet := _sheet(el.id, true)
		if text.strip_edges() == "":
			sheet.erase(field)
		else:
			sheet[field] = text
		if sheet.is_empty():
			Project.data.cast.erase(el.id)
	notes_dirty = true
	save_timer.start()


## Fechou um painel de texto: o que foi escrito vira um passo do histórico.
func _notes_closed() -> void:
	if notes_dirty:
		notes_dirty = false
		_changed()
	_refresh_inspector()
	tracks_view.queue_redraw()


## Legenda de direção: mostra o comentário dos keyframes do instante atual (e por alguns segundos depois).
func _refresh_caption() -> void:
	if caption_box == null:
		return
	var found := []
	if not exporting:
		var take := Project.current_take()
		var titles := {}
		for el in take.get("elements", []):
			titles[el.id] = String(el.get("title", ""))
		for trk in take.get("tracks", []):
			for k in trk.get("keys", []):
				var kt := float(k.t)
				if Direction.note_of(k) != "" and not _is_hidden(trk.elementId) and kt <= time + Anim.SAME_TIME and time < kt + CAPTION_SECONDS:
					found.append([kt, "%s: %s" % [titles.get(trk.elementId, ""), Direction.note_of(k)]])
		found.sort_custom(func(a, b): return a[0] < b[0])
	var lines := PackedStringArray()
	for f in found.slice(-2):
		lines.append(f[1])
	caption_label.text = "\n".join(lines)
	caption_box.visible = not lines.is_empty()
	caption_box.reset_size()


# ---------------------------------------------------------------- roteiro de direção

## O que o painel do roteiro mostra: regras do filme, descrição de cada cena e os comentários em ordem.
func _script_model() -> Dictionary:
	var rules: Dictionary = Project.data.get("direction", {})
	var scenes := []
	var notes := []
	var acc := 0.0
	for c in _clips():
		var take := Project.find_take(c.takeId)
		var t_in := float(c["in"])
		var t_out := float(c.out)
		scenes.append({"start": acc, "end": acc + t_out - t_in, "note": String(c.get("note", ""))})
		var titles := {}
		for el in take.get("elements", []):
			titles[el.id] = String(el.get("title", ""))
		for trk in take.get("tracks", []):
			for k in trk.get("keys", []):
				var kt := float(k.t)
				if Direction.note_of(k) != "" and not c.get("hidden", []).has(trk.elementId) and kt >= t_in - 0.011 and kt <= t_out + 0.011:
					notes.append({"t": acc + clamp(kt, t_in, t_out) - t_in, "who": titles.get(trk.elementId, ""), "note": Direction.note_of(k)})
		acc += t_out - t_in
	notes.sort_custom(func(a, b): return a.t < b.t)
	return {"style": String(rules.get("style", "")), "never": String(rules.get("never", "")), "scenes": scenes, "notes": notes}


func _open_script() -> void:
	if script_panel == null:
		script_panel = ScriptPanel.new()
		script_panel.theme = theme
		add_child(script_panel)
		script_panel.text_edited.connect(_script_edited)
		script_panel.jump.connect(_script_jump)
		script_panel.copy_pressed.connect(_copy_script)
		script_panel.export_pressed.connect(_script_export)
		script_panel.popup_hide.connect(_notes_closed)
	script_panel.open_with(_script_model())
	script_panel.popup(Rect2i(int(size.x * 0.5) - 380, 24, 760, 0))
	script_panel.reset_size()


func _script_jump(film_time: float) -> void:
	script_panel.hide()
	_film_seek(film_time)
	_refresh_inspector()


func _script_export(scope: String) -> void:
	script_panel.hide()
	_export(scope, true)


func _script_edited(field: String, index: int, text: String) -> void:
	if field == "scene":
		var clips := _clips()
		if index < 0 or index >= clips.size():
			return
		if text.strip_edges() == "":
			clips[index].erase("note")
		else:
			clips[index].note = text
	else:
		var rules: Dictionary = Project.data.get("direction", {})
		if text.strip_edges() == "":
			rules.erase(field)
		else:
			rules[field] = text
		if rules.is_empty():
			Project.data.erase("direction")
		else:
			Project.data.direction = rules
	notes_dirty = true
	save_timer.start()


## Copia o roteiro em texto para colar na conversa com a IA (sem gravar nada).
func _copy_script() -> String:
	var text := Direction.markdown(_direction_doc("film", "filme.mp4"))
	DisplayServer.clipboard_set(text)
	_toast(tr("SCRIPT_COPIED"))
	return text


## As cenas do filme (ou só a atual), com a caixa de cada elemento, para montar o roteiro.
func _direction_scenes(scope: String) -> Array:
	var out := []
	var boxes := {}   # id do take -> {id do elemento: caixa local}
	var built_other := false
	var acc := 0.0
	var clips := _clips()
	for i in clips.size():
		var c: Dictionary = clips[i]
		if scope == "scene" and i != sel_clip:
			continue
		var take := Project.find_take(c.takeId)
		if not boxes.has(c.takeId):
			if c.takeId != Project.current_take_id or built_other:
				world.build(take)   # monta o cenário dessa cena só para medir os elementos
				built_other = true
			var b := {}
			for el in take.get("elements", []):
				if el.kind in Direction.SEEN:
					b[el.id] = world.local_aabb(el.id)
			boxes[c.takeId] = b
		out.append({"clip": c, "take": take, "start": acc, "boxes": boxes[c.takeId]})
		acc += _clip_len(c)
	if built_other:
		_rebuild_all()
	return out


func _export_height() -> int:
	return 720 if "--record-test" in OS.get_cmdline_user_args() else export_height


func _direction_doc(scope: String, file: String) -> Dictionary:
	var scenes := _direction_scenes(scope)
	var total := 0.0
	for sc in scenes:
		total += _clip_len(sc.clip)
	var out_size := Recorder.output_size(aspect, _export_height())
	return Direction.build(Project.data, scenes, {"file": file, "fps": 30, "frames": int(ceil(total * 30)),
		"width": out_size.x, "height": out_size.y, "aspect": aspect})


# ---------------------------------------------------------------- exportação
#
# Toda gravação monta uma pasta em Exportados com o vídeo, o roteiro de direção (texto e dados),
# a trilha da câmera e os quadros de referência. Com os guias, vão também o vídeo de profundidade
# e o de máscaras, quadro a quadro com o vídeo principal.

## Uma passada de gravação. Devolve o erro ("" se deu certo).
func _record_pass(label: String, sample_fn: Callable, duration: float, path: String, out_size: Vector2i, fps := 30) -> String:
	export_step = label
	var result := []
	recorder.finished.connect(func(p, e): result.append_array([p, e]), CONNECT_ONE_SHOT)
	recorder.record(sub_viewport, sample_fn, duration, fps, path, out_size)
	while result.is_empty():
		await get_tree().process_frame
	return String(result[1])


## Cada renderizador trata a cor de um shader próprio de um jeito (o do iPad converte de linear
## para sRGB no fim; o de compatibilidade não). Em vez de supor, mede: pinta tudo de cinza 0,5 e
## vê que cinza chega na imagem. Devolve true se o shader precisa desfazer a conversão.
func _depth_needs_linear(sample_fn: Callable) -> bool:
	world.set_look("depth", {"probe": 0.5})
	sample_fn.call(0.0)
	for i in 2:
		await RenderingServer.frame_post_draw
	var img := sub_viewport.get_texture().get_image()
	var same := 0
	var brighter := 0
	for y in range(0, img.get_height(), 8):
		for x in range(0, img.get_width(), 8):
			var r := img.get_pixel(x, y).r
			if abs(r - 0.5) < 0.04:
				same += 1
			elif abs(r - 0.735) < 0.04:
				brighter += 1
	return brighter > same


static func _mask_color(i: int) -> Color:
	return Color.from_hsv(fmod(0.08 + i * 0.6180339, 1.0), 0.9 if i % 2 == 0 else 0.55, 1.0 if i % 3 != 2 else 0.7)


static func _write_text(path: String, text: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	return true


## scope: "film" (todas as cenas em ordem) ou "scene" (só a cena atual). guides: grava também
## a profundidade e as máscaras.
func _export(scope: String, guides: bool) -> void:
	if recorder.recording or exporting:
		return
	var cam_el := Project.active_camera()
	if cam_el.is_empty():
		_toast(tr("NO_CAMERA"))
		return
	exporting = true
	playing = false
	play_button.icon = Icons.tex("play")
	record_button.disabled = true
	_pip_off()
	caption_box.visible = false
	var back_film_t := _film_t()
	var base := "filme" if scope == "film" else "cena"
	var folder := "%s_%s" % [ProjectFile.slug(String(Project.data.get("name", ""))), ProjectFile.stamp_compact()]
	var dir := OS.get_user_data_dir().path_join("Exportados").path_join(folder)
	DirAccess.make_dir_recursive_absolute(dir.path_join("quadros"))
	var out_size := Recorder.output_size(aspect, _export_height())
	var doc := _direction_doc(scope, base + ".mp4")
	var sample_fn: Callable = _seq_apply
	var duration := _seq_total()
	if scope == "scene":
		var take := Project.current_take()
		var clip := _cur_clip()
		var from: float = float(clip["in"])
		world.cams[cam_el.id].current = true
		world.set_gizmos_visible(false)
		world.set_hidden(_hidden())
		sample_fn = func(t): world.apply_time(take, from + t)
		duration = _clip_len(clip)
	doc.files = [{"file": base + ".mp4", "what": "video"}, {"file": "direcao.json", "what": "data"}, {"file": "camera.txt", "what": "camera"}]

	var err: String = await _record_pass(tr("EXPORT_STEP_VIDEO"), sample_fn, duration, dir.path_join(base + ".mp4"), out_size)
	if err == "" and guides:
		var far := 20.0
		for sc in doc.scenes:
			for s in sc.samples:
				for it in s.items:
					far = max(far, float(it.distance_m) * 1.5)
		far = min(far, 4000.0)
		var undo_srgb: bool = await _depth_needs_linear(sample_fn)
		world.set_look("depth", {"near": DEPTH_NEAR, "far": far, "to_linear": undo_srgb})
		err = await _record_pass(tr("EXPORT_STEP_DEPTH"), sample_fn, duration, dir.path_join("profundidade.mp4"), out_size)
		if err == "":
			var by_id := {}
			var legend := []
			for i in doc.cast.size():
				var col := _mask_color(i)
				doc.cast[i].mask_color = "#" + col.to_html(false)
				legend.append({"title": doc.cast[i].title, "color": doc.cast[i].mask_color})
				for id in doc.cast[i].ids:
					by_id[id] = col
			world.set_look("mask", {"colors": by_id})
			err = await _record_pass(tr("EXPORT_STEP_MASKS"), sample_fn, duration, dir.path_join("mascaras.mp4"), out_size)
			doc.passes = {
				"depth": {"file": "profundidade.mp4", "encoding": "log", "near_m": DEPTH_NEAR, "far_m": snappedf(far, 0.01), "srgb_undone_in_shader": undo_srgb,
					"formula": "z = near_m * (far_m / near_m) ^ (1 - v), v = gray / 255; white = near, black = far or sky"},
				"masks": {"file": "mascaras.mp4", "background": "#000000", "legend": legend},
			}
			doc.files.append({"file": "profundidade.mp4", "what": "depth"})
			doc.files.append({"file": "mascaras.mp4", "what": "masks"})
		world.set_look("beauty")
	if err == "":
		# quadros de referência: começo e fim de cada cena e cada keyframe comentado
		export_step = tr("EXPORT_STEP_STILLS")
		var shots := []
		var used := {}
		for sc in doc.scenes:
			var marks := [[sc.frames[0], tr("STILL_START") % sc.index]]
			for ev in sc.events:
				marks.append([ev.frame, "%s: %s" % [ev.who, ev.note]])
			marks.append([sc.frames[1], tr("STILL_END") % sc.index])
			for m in marks:
				if used.has(m[0]) or shots.size() >= MAX_STILLS:
					continue
				used[m[0]] = true
				var file := "quadros/q%05d.jpg" % m[0]
				shots.append({"t": float(m[0]) / 30.0, "path": dir.path_join(file)})
				sc.stills.append({"t": snappedf(float(m[0]) / 30.0, 0.001), "frame": m[0], "file": file, "why": m[1]})
		await recorder.stills(sub_viewport, sample_fn, shots, out_size)
		if not (_write_text(dir.path_join("direcao.json"), Direction.to_json(doc)) and _write_text(dir.path_join("roteiro.md"), Direction.markdown(doc))
				and _write_text(dir.path_join("camera.txt"), Direction.camera_re10k(doc))):
			err = tr("SAVE_FAILED")
	var gallery := ""
	if err == "" and Engine.has_singleton(Recorder.NATIVE_SINGLETON):
		var video: Object = Engine.get_singleton(Recorder.NATIVE_SINGLETON)
		var gerr: String = video.save_to_gallery(dir.path_join(base + ".mp4"))
		if gerr == "pending":  # iOS: a permissão da galeria é assíncrona
			gerr = await video.gallery_saved
		gallery = " · " + (tr("SAVED_TO_GALLERY") if gerr == "" else gerr)
	exporting = false
	export_step = ""
	last_export_dir = dir
	record_button.disabled = false
	_film_seek(back_film_t)
	_rebuild_all()
	var message: String = (tr("EXPORT_DONE") % folder) if err == "" else (tr("EXPORT_FAILED") % err)
	status_label.text = message + gallery
	_toast(message)
	if err == "" and is_pc() and not ("--shot" in OS.get_cmdline_user_args() or "--record-test" in OS.get_cmdline_user_args()):
		OS.shell_open(dir)   # no computador a pasta abre sozinha no fim
	print("EXPORTADO ", dir, " ", err)
	export_finished.emit(dir, err)
	if "--record-test" in OS.get_cmdline_user_args():
		get_tree().quit(0 if err == "" else 1)


# ---------------------------------------------------------------- correções do vídeo gerado

func _open_corrections() -> void:
	if recorder.recording or exporting:
		return
	playing = false
	play_button.icon = Icons.tex("play")
	if corrections == null:
		corrections = CorrectionPanel.new(self)
		corrections.theme = theme
		add_child(corrections)
		# os avisos continuam por cima da tela de correções
		toast_box.reparent(self)
		move_child(toast_box, -1)
	_pip_off()
	caption_box.visible = false
	corrections.open()


## film_t >= 0: a cena 3D abre no instante que estava sendo visto no vídeo.
func _corrections_closed(film_t: float) -> void:
	_rebuild_all()
	if film_t >= 0.0:
		_film_seek(film_t)
		_refresh_inspector()


func _pick_video() -> void:
	var plugin := _file_plugin()
	if plugin != null:
		picking_video = true
		plugin.pick_file()
		return
	_pick_file(tr("FIX_IMPORT"), false, "", _import_video, "*.mp4, *.mov, *.m4v, *.webm ; Video")


## Copia o vídeo para o app e extrai os quadros. Devolve "" ou o erro.
func _import_video(source: String) -> String:
	if corrections == null or corrections.busy or exporting:
		return "busy"
	var id := Project.uid()
	var folder := Corrections.DIR + "/" + id
	DirAccess.make_dir_recursive_absolute(folder)
	var ext := source.get_extension().to_lower()
	var local := folder + "/video." + (ext if ext in ["mp4", "mov", "m4v", "webm"] else "mp4")
	var name := source.get_file()
	# no Android vem um content:// sem nome legível
	if source.begins_with("content://"):
		name = "video.mp4"
	if not ProjectFile.copy_file(source, local):
		_toast(tr("FIX_IMPORT_FAILED") % name)
		return "copy"
	corrections.busy = true
	corrections._stop()
	corrections._refresh_form()
	corrections.status.text = tr("FIX_READING")
	var reader := VideoFrames.new()
	add_child(reader)
	reader.progress.connect(func(done, total): corrections.status.text = "%s %d%s" % [tr("FIX_READING"), done, "/%d" % total if total > 0 else ""])
	var err: String = await reader.extract(local, folder + "/quadros", Corrections.REVIEW_FPS, Corrections.REVIEW_EDGE)
	reader.queue_free()
	corrections.busy = false
	var count := VideoFrames.count(folder + "/quadros")
	var first := Image.load_from_file(VideoFrames.frame_path(folder + "/quadros", 0)) if err == "" and count > 0 else null
	if first == null:
		AiPackage.remove_dir(folder)
		corrections.reload()
		_toast(tr("FIX_IMPORT_FAILED") % (err if err != "" else name))
		return err if err != "" else "empty"
	var old := String(Corrections.video(Project.data).get("id", "")).get_file()
	Corrections.set_video(Project.data, {"id": id, "name": name, "file": local.get_file(), "duration": snappedf(float(count) / Corrections.REVIEW_FPS, 0.001),
		"width": first.get_width(), "height": first.get_height()})
	# o vídeo anterior continua no aparelho: Desfazer volta para ele e para as marcas dele
	if old != "":
		print("CORRECOES vídeo anterior guardado em ", old)
	_changed()
	corrections.t = 0.0
	corrections.reload()
	_toast(tr("FIX_IMPORTED"))
	return ""


## Pacote de correção: o que foi marcado, o quadro com a área e, quando o vídeo bate com o filme
## 3D, só as tomadas afetadas (previs, profundidade, máscaras e prompt) já com a cena atualizada.
func _export_corrections(profile: Dictionary) -> void:
	if corrections == null or corrections.busy or not corrections.has_video() or Corrections.items(Project.data).is_empty():
		return
	corrections._stop()
	corrections.busy = true
	corrections._refresh_form()
	var aligned := Corrections.matches(float(Corrections.video(Project.data).duration), _seq_total()) and not Project.active_camera().is_empty()
	var info := {"frames_dir": corrections.frames_dir(), "video": Corrections.video(Project.data).duplicate(),
		"round": int(Project.data.corrections.get("round", 1)), "items": Corrections.items(Project.data).duplicate(true), "shots_3d": aligned}
	# os botões ficam parados até o fim; a prévia 3D sai para não disputar a cena com a gravação
	corrections.previs_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var t := corrections.t
	var on_progress := func(f, total): corrections.status.text = "%s %d/%d" % [export_step, f, total]
	recorder.progress.connect(on_progress)
	var back_aspect := aspect
	aspect = Corrections.aspect_of(int(info.video.width), int(info.video.height), aspect)
	await _export_zip(profile, info)
	aspect = back_aspect
	recorder.progress.disconnect(on_progress)
	corrections.busy = false
	corrections.t = t
	corrections.reload()
	corrections.status.text = status_label.text
	if FileAccess.file_exists(last_export_dir):
		_deliver_package(last_export_dir)


## No iPad e no Android a pessoa escolhe onde salvar o pacote, para anexar no chat da IA.
func _deliver_package(path: String) -> void:
	if "--shot" in OS.get_cmdline_user_args():
		return
	var plugin := _file_plugin()
	if plugin != null:
		plugin.export_file(ProjectSettings.globalize_path(path))
	elif OS.has_feature("android"):
		_pick_file(tr("FIX_EXPORT"), true, path.get_file(), func(dest):
			_toast(tr("FIX_SAVED") if ProjectFile.copy_file(path, dest) else tr("SAVE_FAILED")), "*.zip ; ZIP")


## Imagens do vídeo para cada correção: o quadro limpo e o quadro com a área marcada.
func _write_correction_frames(dir: String, info: Dictionary) -> bool:
	var count := VideoFrames.count(info.frames_dir)
	for n in info.items.size():
		var item: Dictionary = info.items[n]
		var at := dir.path_join("correcoes/%02d" % (n + 1))
		DirAccess.make_dir_recursive_absolute(at)
		var times := {"quadro": float(item.start)}
		if float(item.end) > float(item.start):
			times["quadro_fim"] = float(item.end)
		for key in times:
			var frame := Image.load_from_file(VideoFrames.frame_path(info.frames_dir, clampi(int(floor(times[key] * Corrections.REVIEW_FPS + 0.001)), 0, count - 1)))
			if frame == null or frame.save_jpg(at.path_join(key + ".jpg"), 0.92) != OK:
				return false
			if not item.area.is_empty() and Corrections.mark(frame, item.area).save_jpg(at.path_join(key + "_marcado.jpg"), 0.92) != OK:
				return false
	return true


# ---------------------------------------------------------------- ZIP para a IA, por tomadas

## Distâncias (m) do ponto mais perto e do mais longe que aparecem na tomada, medidas na imagem.
func _depth_range(sample_fn: Callable, duration: float, undo_srgb: bool, out_size: Vector2i) -> Vector2:
	const NEAR := 0.1
	const FAR := 4000.0
	var hi := 0.0
	var lo := 1.0
	world.set_look("depth", {"near": NEAR, "far": FAR, "to_linear": undo_srgb})
	var probes := []   # no tamanho do vídeo: o enquadramento da vista do editor é outro
	for i in 5:
		probes.append({"t": duration * i / 4.0, "path": "user://profundidade-%d.png" % i})
	await recorder.stills(sub_viewport, sample_fn, probes, out_size)
	for probe in probes:
		var img := Image.load_from_file(probe.path)
		DirAccess.remove_absolute(probe.path)
		if img == null:
			continue
		for y in range(0, img.get_height(), 4):
			for x in range(0, img.get_width(), 4):
				var v := img.get_pixel(x, y).r
				if v > 0.004:   # preto é céu
					hi = max(hi, v)
					lo = min(lo, v)
	if hi <= 0.0:
		return Vector2(DEPTH_NEAR, 100.0)
	var near: float = NEAR * pow(FAR / NEAR, 1.0 - hi)
	var far: float = NEAR * pow(FAR / NEAR, 1.0 - lo)
	return Vector2(near, max(far * 1.05, near * 1.5))


## Um ZIP com o filme dividido em tomadas que o modelo do perfil aceita: de cada uma, o previs, a
## profundidade, as máscaras, o primeiro e o último quadro e o prompt; mais as referências e o filme todo.
## Com `fix` (ver _export_corrections) sai o pacote de correção: só as tomadas afetadas.
func _export_zip(profile: Dictionary, fix := {}) -> void:
	if recorder.recording or exporting:
		return
	var use_3d: bool = fix.is_empty() or fix.shots_3d
	if use_3d and Project.active_camera().is_empty():
		_toast(tr("NO_CAMERA"))
		return
	exporting = true
	playing = false
	play_button.icon = Icons.tex("play")
	record_button.disabled = true
	_pip_off()
	caption_box.visible = false
	var back_film_t := _film_t()
	var scenes := _direction_scenes("film")
	var fps := int(profile.fps)
	var out_size := Shots.size(aspect, profile)
	var name := "%s_%s" % [ProjectFile.slug(String(Project.data.get("name", ""))), ProjectFile.stamp_compact()]
	if not fix.is_empty():
		name = "correcoes-" + name
	var base := OS.get_user_data_dir().path_join("Exportados")
	var dir := base.path_join(name)
	DirAccess.make_dir_recursive_absolute(dir.path_join("filme") if fix.is_empty() else dir)
	var total := _seq_total()
	var video := {"file": "previs.mp4", "fps": fps, "frames": int(round(total * fps)), "width": out_size.x, "height": out_size.y, "aspect": aspect}
	var film := Direction.build(Project.data, scenes, video)
	var colors := {}   # título → cor, a mesma em todas as tomadas
	var legend := []
	var by_id := {}
	var refs := {}     # título → arquivos no pacote
	for i in film.cast.size():
		var c: Dictionary = film.cast[i]
		colors[c.title] = _mask_color(i)
		legend.append({"title": c.title, "color": "#" + _mask_color(i).to_html(false)})
		for id in c.ids:
			by_id[id] = colors[c.title]
			for ref in _sheet(id).get("refs", []):
				var src := ProjectFile.REF_DIR + "/" + String(ref).get_file()
				if not FileAccess.file_exists(src):
					continue
				DirAccess.make_dir_recursive_absolute(dir.path_join("referencias"))
				var file := "referencias/%s-%d.%s" % [ProjectFile.slug(c.title), refs.get(c.title, []).size() + 1, src.get_extension()]
				if DirAccess.copy_absolute(src, dir.path_join(file)) == OK:
					refs[c.title] = refs.get(c.title, []) + [file]
	var pack := {"format": AiPackage.FORMAT, "version": AiPackage.VERSION, "project": String(Project.data.get("name", "")),
		"profile": profile, "size": [out_size.x, out_size.y], "aspect": aspect, "duration": snappedf(total, 0.001),
		"references": refs, "masks": legend, "shots": []}

	film.files = [{"file": "previs.mp4", "what": "video"}, {"file": "direcao.json", "what": "data"}, {"file": "camera.txt", "what": "camera"}]
	var err := ""
	if fix.is_empty():
		err = await _record_pass(tr("EXPORT_STEP_VIDEO"), _seq_apply, total, dir.path_join("filme/previs.mp4"), out_size, fps)
	var plan := Shots.plan(scenes, profile) if use_3d else []
	var marked := {}   # tomada → números das correções
	if not fix.is_empty():
		marked = Corrections.affected(plan, fix.items)
		plan = plan.filter(func(s): return marked.has(s.index))
	var undo_srgb := false
	var measured := false
	var done := 0
	for shot in plan:
		if err != "":
			break
		var sdir := AiPackage.shot_dir(shot.index)
		var at := dir.path_join(sdir)
		DirAccess.make_dir_recursive_absolute(at)
		# os quadros além do filme (grade do modelo) repetem o último
		var last: float = float(shot.frames - 1) / fps
		var from: float = shot.start + 0.00001
		var sample_fn := func(t): _seq_apply(from + min(t, last))
		var length: float = (shot.gen_frames - 0.5) / fps
		done += 1
		var step := " %d/%d" % [done, plan.size()]
		err = await _record_pass(tr("EXPORT_STEP_VIDEO") + step, sample_fn, length, at.path_join("previs.mp4"), out_size, fps)
		if err != "":
			break
		sample_fn.call(0.0)
		if not measured:
			measured = true
			undo_srgb = await _depth_needs_linear(sample_fn)
		var span := await _depth_range(sample_fn, last, undo_srgb, out_size)
		world.set_look("depth", {"near": span.x, "far": span.y, "to_linear": undo_srgb, "disparity": true})
		err = await _record_pass(tr("EXPORT_STEP_DEPTH") + step, sample_fn, length, at.path_join("profundidade.mp4"), out_size, fps)
		if err == "":
			world.set_look("mask", {"colors": by_id})
			err = await _record_pass(tr("EXPORT_STEP_MASKS") + step, sample_fn, length, at.path_join("mascaras.mp4"), out_size, fps)
		world.set_look("beauty")
		if err != "":
			break
		export_step = tr("EXPORT_STEP_STILLS") + step
		var stills := [{"t": 0.0, "path": at.path_join("inicio.jpg")}, {"t": last, "path": at.path_join("fim.jpg")}]
		if await recorder.stills(sub_viewport, sample_fn, stills, out_size) != stills.size():
			err = tr("SAVE_FAILED")
		var doc := Direction.build(Project.data, Shots.scenes_of(shot, scenes),
			{"file": "previs.mp4", "fps": fps, "frames": shot.frames, "width": out_size.x, "height": out_size.y, "aspect": aspect})
		var info := {"index": shot.index, "dir": sdir, "join": shot.join, "start": snappedf(shot.start, 0.001), "end": snappedf(shot.end, 0.001),
			"frames": shot.gen_frames, "use_frames": shot.frames,
			"depth": {"encoding": "disparity", "near_m": snappedf(span.x, 0.001), "far_m": snappedf(span.y, 0.001)}}
		var prompt := AiPackage.prompt(doc, info, refs)
		if not fix.is_empty():
			info["corrections"] = marked[shot.index]
			prompt += Corrections.prompt_section(marked[shot.index], fix.items, shot.start)
			# os quadros do vídeo dos dois lados da tomada, para a emenda com o que não muda
			var count := VideoFrames.count(fix.frames_dir)
			var sides := {"video_antes": int(floor(shot.start * Corrections.REVIEW_FPS)) - 1, "video_depois": int(ceil(shot.end * Corrections.REVIEW_FPS))}
			for key in sides:
				if sides[key] >= 0 and sides[key] < count:
					DirAccess.copy_absolute(VideoFrames.frame_path(fix.frames_dir, sides[key]), at.path_join(key + ".jpg"))
		pack.shots.append(info)
		if not (_write_text(at.path_join("tomada.json"), JSON.stringify(info, "  ")) and _write_text(at.path_join("prompt.md"), prompt)):
			err = tr("SAVE_FAILED")
	world.set_look("beauty")
	if err == "" and not fix.is_empty():
		var out := {"format": Corrections.FORMAT, "version": Corrections.VERSION, "project": pack.project, "round": fix.round,
			"video": fix.video, "profile": profile, "size": pack.size, "aspect": aspect, "references": refs, "masks": legend,
			"items": fix.items, "shots": pack.shots}
		if not (_write_correction_frames(dir, fix) and _write_text(dir.path_join("correcoes.json"), JSON.stringify(out, "  "))
				and _write_text(dir.path_join("LEIA-ME.md"), Corrections.readme(out))):
			err = tr("SAVE_FAILED")
	if err == "" and fix.is_empty() and not (_write_text(dir.path_join("pacote.json"), JSON.stringify(pack, "  ")) and _write_text(dir.path_join("LEIA-ME.md"), AiPackage.readme(pack))
			and _write_text(dir.path_join("filme/direcao.json"), Direction.to_json(film)) and _write_text(dir.path_join("filme/roteiro.md"), Direction.markdown(film))
			and _write_text(dir.path_join("filme/camera.txt"), Direction.camera_re10k(film))):
		err = tr("SAVE_FAILED")
	var zip_path := dir + ".zip"
	if err == "":
		export_step = tr("EXPORT_STEP_ZIP")
		status_label.text = export_step
		await get_tree().process_frame
		if AiPackage.zip_dir(dir, zip_path) != "":
			err = tr("SAVE_FAILED")
			DirAccess.remove_absolute(zip_path)
		else:
			AiPackage.remove_dir(dir)   # tudo já está no ZIP
	exporting = false
	export_step = ""
	last_export_dir = zip_path
	record_button.disabled = false
	_film_seek(back_film_t)
	_rebuild_all()
	var message: String = (tr("EXPORT_DONE") % (name + ".zip")) if err == "" else (tr("EXPORT_FAILED") % err)
	status_label.text = message
	_toast(message)
	if err == "" and is_pc() and not "--shot" in OS.get_cmdline_user_args():
		OS.shell_open(base)
	print("EXPORTADO ", zip_path, " ", err)
	export_finished.emit(zip_path, err)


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
	if "hidden" in extra:
		_toggle_hidden(_ux_el("Raffi").id)
		_toggle_hidden(_ux_el("Caranguejo 1").id)
		_select(_ux_el("Mesa").id)
	if "chatkey" in extra:
		Secrets.write("claude_key", "")
		_toggle_chat()
	var ch := extra.find("chat")
	if ch >= 0:
		await _chat_checks(extra[ch + 1])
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
			print("CLAUDE importou: ", got.title, " partes=", got.props.parts.size(), " aviso=", toast_label.text)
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
			print("AI importou: ", Project.current_take().elements[-1].title, " aviso=", toast_label.text)
			for i in 10:
				await get_tree().process_frame
	if "saved" in extra:
		print("SALVO nome=", Project.data.get("name", ""), " cenas=", _clips().size(), " elementos=", Project.current_take().elements.size(), " aviso=", load_error)
	if "projects" in extra:
		_open_projects()
	if "notes" in extra:
		_film_seek(4.0)
		_select(_ux_el("Caranguejo 1").id)
		_open_notes()
	if "script" in extra:
		_open_script()
	if "caption" in extra:
		_film_seek(4.3)
		_select(_ux_el("Caranguejo 1").id)
	if "pacote" in extra:
		export_height = 360
		await _export("film", true)
		_package_checks(last_export_dir)
	if "pacote2" in extra:
		# filme com duas cenas de takes diferentes: os guias têm que continuar valendo depois da troca de cena
		for i in 3:
			await get_tree().process_frame
		_scene_add("after")
		_toggle_hidden(_ux_el("Barco").id)
		export_height = 180
		await _export("film", true)
		_package2_checks(last_export_dir)
	if "zip" in extra:
		# duas cenas contínuas e uma referência, com um perfil pequeno para o CI
		for i in 3:
			await get_tree().process_frame
		_scene_add("after")
		var img := Image.create(8, 8, false, Image.FORMAT_RGB8)
		img.save_png("user://ref-teste.png")
		_add_ref(_ux_el("Raffi").id, "user://ref-teste.png")
		var profile: Dictionary = Shots.profiles()[0].duplicate()
		profile.merge({"short_edge": 180, "size_multiple": 4, "min_frames": 39, "max_frames": 141}, true)
		await _export_zip(profile)
		_zip_checks(last_export_dir)
	if "correcoes" in extra:
		await _correction_checks("fora" in extra)
	if "transicao" in extra:
		for i in 3:
			await get_tree().process_frame
		export_height = 360
		await _transition_checks()
	if "ux" in extra:
		await _ux_checks()
	if "pilot" in extra:
		_set_pilot(true)
	var pick := extra.find("pick")
	if pick >= 0:
		_select(_ux_el(extra[pick + 1]).id)
	if "help" in extra:
		_open_help()
	if "history" in extra:
		_commit(_ux_el("Mesa"), {"pos": Anim.v3(_ux_el("Mesa").pos) + Vector3(0.5, 0, 0)})
		_history_commit()
		_scene_add("after")
		_history_commit()
		_undo()
		history_menu.show_popup()
	if "zoomout" in extra:
		for i in 4:
			await get_tree().process_frame
		_tl_set_pps(_tl_pps_min() * 1.6, _tl_x0())
	if "export" in extra:
		await _export("film", false)
		print("EXPORT quadros=", int(ceil(_seq_total() * 30)), " pasta=", last_export_dir.get_file())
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
	if "toast" in extra:
		_toast(tr("HIST_UNDONE") % (tr("HIST_EDIT") % "Mesa"))
		for i in 2:
			await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("SHOT ", path)
	get_tree().quit()


# ---------------------------------------------------------------- prova do pacote para a IA (desktop/CI)
# Exporta o exemplo com os guias e confere o que saiu. Roda com: -- --shot <png> raffi pacote

func _pk(ok: bool, what: String) -> void:
	print(("PACOTE ok: " if ok else "PACOTE FALHA: ") + what)


func _package_checks(dir: String) -> void:
	var doc = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("direcao.json")))
	_pk(doc is Dictionary and doc.get("format", "") == Direction.FORMAT, "direcao.json abre e tem o formato do roteiro")
	if not doc is Dictionary:
		print("PACOTE fim")
		return
	var frames := int(doc.video.frames)
	for pass_name in ["filme", "profundidade", "mascaras"]:
		var n := DirAccess.get_files_at(dir.path_join(pass_name + "_frames")).size()
		_pk(n == frames and frames > 0, "%s: %d quadros (esperado %d)" % [pass_name, n, frames])
	var md := FileAccess.get_file_as_string(dir.path_join("roteiro.md"))
	_pk(md.contains("percebeu o barco chegando") and md.contains("remos na água") and md.contains("mascaras.mp4") and not md.contains("DIR_"),
		"roteiro.md traz os comentários, a lista negativa e os guias")
	var cam_lines := FileAccess.get_file_as_string(dir.path_join("camera.txt")).strip_edges().split("\n")
	_pk(cam_lines.size() == frames + 1 and cam_lines[1].split(" ").size() == 19, "camera.txt tem uma linha por quadro")
	var stills := 0
	var missing := 0
	for sc in doc.scenes:
		for st in sc.stills:
			stills += 1
			if not FileAccess.file_exists(dir.path_join(st.file)):
				missing += 1
	_pk(stills >= 4 and missing == 0, "%d quadros de referência salvos" % stills)
	var events: Array = doc.scenes[0].events
	_pk(events.size() == 3 and events[0].who == "Caranguejo 1" and int(events[0].frame) == 120 and events[2].who == "Câmera A",
		"os 3 comentários do exemplo estão no roteiro, com o quadro exato")
	var boat: Dictionary = doc.cast.filter(func(c): return c.title == "Barco")[0]
	_pk(boat.never == ["remos na água", "motor"] and boat.animated and String(boat.mask_color).begins_with("#"), "a ficha do barco vai com descrição, nunca mostrar e cor da máscara")

	# máscaras: a cor de cada elemento aparece dentro da caixa que o roteiro dá para ele
	var mid := int(frames / 2)
	var mask := Image.load_from_file(dir.path_join("mascaras_frames/%05d.png" % mid))
	var sample := {}
	for s in doc.scenes[0].samples:
		if int(s.frame) == mid:
			sample = s
	var legend := {}
	for c in doc.cast:
		legend[c.title] = Color(String(c.mask_color))
	var found := {}
	var unknown := 0
	var total := 0
	for y in range(0, mask.get_height(), 2):
		for x in range(0, mask.get_width(), 2):
			var px := mask.get_pixel(x, y)
			total += 1
			var who := ""
			if px.r + px.g + px.b < 0.12:
				who = "(fundo)"
			else:
				for title in legend:
					var lc: Color = legend[title]
					if abs(px.r - lc.r) + abs(px.g - lc.g) + abs(px.b - lc.b) < 0.12:
						who = title
						break
			if who == "":
				unknown += 1
				continue
			if not found.has(who):
				found[who] = []
			found[who].append(Vector2(float(x) / mask.get_width(), float(y) / mask.get_height()))
	var expected := 0
	var matched := 0
	for it in sample.get("items", []):
		if float(it.height) < 0.04:
			continue
		expected += 1
		var box := Rect2(it.box[0], it.box[1], it.box[2], it.box[3]).grow(0.02)
		for p in found.get(it.el, []):
			if box.has_point(p):
				matched += 1
				break
	_pk(not sample.is_empty() and expected >= 6 and matched == expected, "máscaras: %d de %d elementos aparecem com a própria cor dentro da caixa do roteiro" % [matched, expected])
	_pk(float(unknown) / max(total, 1) < 0.05, "máscaras: só cores da legenda e fundo preto (%.1f%% de mistura nas bordas)" % (100.0 * unknown / max(total, 1)))

	# profundidade: o cinza de um ponto do mar confere com a distância calculada pela câmera do roteiro
	var depth := Image.load_from_file(dir.path_join("profundidade_frames/00000.png"))
	var row: Array = doc.camera_track.frames[0]
	var cam := Transform3D(Basis(Quaternion(row[3], row[4], row[5], row[6])), Vector3(row[0], row[1], row[2]))
	var tx: float = tan(deg_to_rad(float(row[7])) * 0.5)
	var ty: float = tx * depth.get_height() / depth.get_width()
	var at := Vector2(0.05, 0.75)
	var ray: Vector3 = cam.basis * Vector3((at.x - 0.5) * 2.0 * tx, -(at.y - 0.5) * 2.0 * ty, -1.0)
	var hit = Plane(Vector3.UP, 0.03).intersects_ray(cam.origin, ray.normalized())
	var near: float = doc.passes.depth.near_m
	var far: float = doc.passes.depth.far_m
	var want: float = 1.0 - log(cam.origin.distance_to(hit) / near) / log(far / near) if hit != null else -1.0
	var got := depth.get_pixel(int(at.x * depth.get_width()), int(at.y * depth.get_height()))
	_pk(hit != null and abs(got.r - want) < 0.03 and abs(got.r - got.g) < 0.01 and abs(got.r - got.b) < 0.01,
		"profundidade: mar a %.1f m sai com cinza %.3f (calculado %.3f)" % [cam.origin.distance_to(hit) if hit != null else -1.0, got.r, want])
	var sky := depth.get_pixel(depth.get_width() / 2, 4)
	var deck := depth.get_pixel(depth.get_width() / 2, depth.get_height() - 4)
	_pk(sky.r < 0.02 and deck.r > 0.5, "profundidade: céu preto (%.2f) e o píer perto da câmera claro (%.2f)" % [sky.r, deck.r])
	# depois da exportação a cena volta ao normal
	var mesa_mesh: MeshInstance3D = world.nodes[_ux_el("Mesa").id].get_child(0).get_child(0)
	_pk(world.look == "beauty" and not exporting and mesa_mesh.material_override is StandardMaterial3D
		and (mesa_mesh.material_override as StandardMaterial3D).shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED
		and world._env.background_color.is_equal_approx(Color("#f0b27a")), "depois de exportar, a cena volta às cores normais")
	print("PACOTE fim")


func _zip_checks(path: String) -> void:
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		print("PACOTE FALHA: o ZIP não abre")
		print("PACOTE fim")
		return
	var files := zip.get_files()
	var pack = JSON.parse_string(zip.read_file("pacote.json").get_string_from_utf8())
	_pk(pack is Dictionary and files.has("LEIA-ME.md") and files.has("filme/roteiro.md") and files.has("filme/direcao.json"), "zip: índice, LEIA-ME e roteiro do filme")
	if not pack is Dictionary:
		print("PACOTE fim")
		return
	var shots: Array = pack.shots
	var used := 0
	for s in shots:
		used += int(s.use_frames)
	_pk(shots.size() == 3 and used == int(round(_seq_total() * 24)), "zip: %d tomadas somam os %d quadros do filme" % [shots.size(), used])
	_pk(shots.all(func(s): return (int(s.frames) - 5) % 17 == 0 and int(s.frames) >= int(s.use_frames)), "zip: quadros na grade do modelo")
	_pk(shots.map(func(s): return s.join) == ["start", "continue", "continue"], "zip: emendas declaradas (%s)" % [shots.map(func(s): return s.join)])
	var complete := true
	var counts := []
	for s in shots:
		for f in ["prompt.md", "tomada.json", "inicio.jpg", "fim.jpg"]:
			complete = complete and files.has(s.dir + "/" + f)
		for f in ["previs", "profundidade", "mascaras"]:
			var n := Array(files).filter(func(p): return String(p).begins_with(s.dir + "/" + f + "_frames/") and String(p).ends_with(".png")).size()
			if n != int(s.frames):
				counts.append([s.dir, f, n, s.frames])
	_pk(complete, "zip: cada tomada tem prompt, dados e quadros inicial e final")
	_pk(counts.is_empty(), "zip: previs, profundidade e máscaras com os quadros da tomada %s" % [counts])
	# o mais perto da tomada fica branco no quadro em que aparece (aqui, o último)
	var img := Image.new()
	img.load_png_from_buffer(zip.read_file(shots[0].dir + "/profundidade_frames/%05d.png" % (int(shots[0].use_frames) - 1)))
	var lit := 0.0
	var dark := 1.0
	for y in range(0, img.get_height(), 2):
		for x in range(0, img.get_width(), 2):
			lit = max(lit, img.get_pixel(x, y).r)
			dark = min(dark, img.get_pixel(x, y).r)
	_pk(lit > 0.85 and dark < 0.05, "zip: profundidade usa a faixa inteira de cinza (%.2f a %.2f)" % [dark, lit])
	var prompt := zip.read_file(shots[0].dir + "/prompt.md").get_string_from_utf8()
	_pk(files.has("referencias/raffi-1.png") and "referencias/raffi-1.png" in prompt and not "PKG_" in prompt and not "DIR_" in prompt, "zip: a referência do Raffi vai no pacote e no prompt")
	zip.close()
	_pk(world.look == "beauty" and not exporting, "zip: depois de exportar, a cena volta ao normal")
	print("PACOTE fim")


func _package2_checks(dir: String) -> void:
	var doc = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("direcao.json")))
	if not doc is Dictionary:
		print("PACOTE FALHA: direcao.json do filme de duas cenas não abre")
		print("PACOTE fim")
		return
	var frames := int(doc.video.frames)
	var second: Dictionary = doc.scenes[1] if doc.scenes.size() > 1 else {}
	_pk(doc.scenes.size() == 2 and frames == 360 and second.get("frames", []) == [240.0, 359.0] and is_equal_approx(float(second.get("start", 0.0)), 8.0),
		"duas cenas: a segunda vai do quadro 240 ao 359, a partir de 8 s")
	var counts := []
	for pass_name in ["filme", "profundidade", "mascaras"]:
		counts.append(DirAccess.get_files_at(dir.path_join(pass_name + "_frames")).size())
	_pk(counts == [frames, frames, frames], "duas cenas: as três passadas têm %d quadros" % frames)
	# na segunda cena (outro take, cenário remontado) as máscaras e a profundidade continuam valendo
	var mask := Image.load_from_file(dir.path_join("mascaras_frames/00300.png"))
	var legend := []
	for c in doc.cast:
		legend.append(Color(String(c.mask_color)))
	var flat := 0
	var other := 0
	for y in range(0, mask.get_height(), 2):
		for x in range(0, mask.get_width(), 2):
			var px := mask.get_pixel(x, y)
			var known: bool = px.r + px.g + px.b < 0.12
			for lc in legend:
				if abs(px.r - lc.r) + abs(px.g - lc.g) + abs(px.b - lc.b) < 0.12:
					known = true
			if known:
				flat += 1
			else:
				other += 1
	_pk(float(other) / max(flat + other, 1) < 0.08, "duas cenas: as máscaras da segunda cena só têm cores da legenda (%.1f%% de mistura)" % (100.0 * other / max(flat + other, 1)))
	var depth := Image.load_from_file(dir.path_join("profundidade_frames/00300.png"))
	var gray := 0
	var lit := 0
	for y in range(0, depth.get_height(), 2):
		for x in range(0, depth.get_width(), 2):
			var px := depth.get_pixel(x, y)
			if abs(px.r - px.g) < 0.02 and abs(px.r - px.b) < 0.02:
				gray += 1
			if px.r > 0.2:
				lit += 1
	var n: int = (depth.get_height() / 2) * (depth.get_width() / 2)
	_pk(gray >= n * 0.99 and lit > n * 0.1, "duas cenas: a profundidade da segunda cena é toda cinza e tem o que mostrar")
	# o Barco foi escondido só na segunda cena
	var boat_color := Color.BLACK
	for c in doc.cast:
		if c.title == "Barco":
			boat_color = Color(String(c.mask_color))
	var boat_px := []
	for f in ["00200", "00300"]:
		var im := Image.load_from_file(dir.path_join("mascaras_frames/%s.png" % f))
		var n_px := 0
		for y in im.get_height():
			for x in im.get_width():
				var q := im.get_pixel(x, y)
				if abs(q.r - boat_color.r) + abs(q.g - boat_color.g) + abs(q.b - boat_color.b) < 0.05:
					n_px += 1
		boat_px.append(n_px)
	var in_doc := []
	for sc in doc.scenes:
		in_doc.append(sc.elements.any(func(e): return e.title == "Barco"))
	_pk(boat_px[0] > 20 and boat_px[1] == 0 and in_doc == [true, false], "escondido na segunda cena: some da gravação e do roteiro só ali (%s px)" % [boat_px])
	_pk(world.look == "beauty" and _clips().size() == 2, "duas cenas: depois de exportar, a cena volta ao normal")
	print("PACOTE fim")


# ---------------------------------------------------------------- prova das correções (desktop/CI)
# Importa um vídeo com a duração do filme, marca erros pela tela e confere o pacote.
# Roda com: -- --shot <png> raffi correcoes (precisa do ffmpeg). Com "fora", o vídeo não bate com o filme.

func _ck(ok: bool, what: String) -> void:
	print(("CORRECAO ok: " if ok else "CORRECAO FALHA: ") + what)


func _correction_checks(off: bool) -> void:
	for i in 3:
		await get_tree().process_frame
	_scene_add("after")
	var seconds := 7.0 if off else _seq_total()
	var source := OS.get_user_data_dir().path_join("teste-gerado.mp4")
	var out := []
	var code := OS.execute(VideoFrames.ffmpeg(), ["-y", "-loglevel", "error", "-f", "lavfi", "-i",
		"testsrc=size=540x960:rate=24:duration=%.3f" % seconds, "-pix_fmt", "yuv420p", "-c:v", "mpeg4", source], out, true)
	_ck(code == 0, "vídeo de teste gerado %s" % [out])
	_open_corrections()
	var err := await _import_video(source)
	_ck(err == "" and corrections.has_video() and abs(corrections.duration() - seconds) < 0.2,
		"vídeo importado: %s, %d quadros, %.2f s" % [err, corrections.frame_count, corrections.duration()])
	for i in 3:
		await get_tree().process_frame
	# marca pela tela: arrasta no quadro, escreve e adiciona
	corrections.seek(2.0)
	var r := corrections.picture_rect()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = r.position + r.size * Vector2(0.2, 0.3)
	corrections._canvas_input(press)
	var move := InputEventMouseMotion.new()
	move.position = r.position + r.size * Vector2(0.6, 0.5)
	corrections._canvas_input(move)
	var release := press.duplicate()
	release.pressed = false
	release.position = move.position
	corrections._canvas_input(release)
	corrections.text_edit.text = "o peixe pula alto demais"
	corrections.save_item()
	var list := Corrections.items(Project.data)
	_ck(list.size() == 1 and list[0].area.size() == 4 and abs(list[0].area[0] - 0.2) < 0.01 and abs(list[0].area[2] - 0.4) < 0.01 and abs(list[0].start - 2.0) < 0.01,
		"área arrastada e texto viram uma correção %s" % [list])
	# trecho, do tipo ajustado na cena 3D
	corrections.seek(seconds - 1.5)
	corrections._toggle_end()
	corrections.seek(seconds - 0.5)
	corrections.type_select.select(1)
	corrections.text_edit.text = "o barco sai do lugar"
	corrections.save_item()
	list = Corrections.items(Project.data)
	_ck(list.size() == 2 and abs(list[1].end - list[1].start - 1.0) < 0.1 and list[1].type == "scene" and list[1].area.is_empty(), "trecho marcado %s" % [list[-1]])
	corrections.edit_item(list[0].id)
	corrections.text_edit.text = "o peixe pula alto demais, deve sair só um pouco da água"
	corrections.save_item()
	_ck(Corrections.items(Project.data).size() == 2 and Corrections.items(Project.data)[0].text.ends_with("da água"), "editar troca o texto sem duplicar")
	corrections.seek(2.0)
	for i in 5:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("correcoes-tela.png")
	var profile: Dictionary = Shots.profiles()[0].duplicate()
	profile.merge({"short_edge": 180, "size_multiple": 4, "min_frames": 39, "max_frames": 90}, true)
	await _export_corrections(profile)
	var zip := ZIPReader.new()
	if zip.open(last_export_dir) != OK:
		_ck(false, "o pacote não abre: " + last_export_dir)
		print("CORRECAO fim")
		return
	var files := zip.get_files()
	var pack = JSON.parse_string(zip.read_file("correcoes.json").get_string_from_utf8())
	var readme := zip.read_file("LEIA-ME.md").get_string_from_utf8()
	_ck(pack is Dictionary and pack.items.size() == 2 and "peixe" in readme and "barco" in readme and not "FIX_" in readme, "pacote: índice e LEIA-ME com as duas correções")
	_ck(files.has("correcoes/01/quadro.jpg") and files.has("correcoes/01/quadro_marcado.jpg") and files.has("correcoes/02/quadro_fim.jpg"), "pacote: quadros do vídeo, com a área marcada")
	var frame := Image.new()
	frame.load_jpg_from_buffer(zip.read_file("correcoes/01/quadro_marcado.jpg"))
	var px := frame.get_pixel(int(frame.get_width() * 0.4), int(frame.get_height() * 0.3) - 2)
	_ck(px.r > 0.8 and px.g < 0.35 and px.b < 0.35, "pacote: o contorno vermelho está na área (%s)" % px)
	var shots: Array = pack.shots if pack is Dictionary else []
	if off:
		_ck(shots.is_empty() and not Array(files).any(func(f): return String(f).begins_with("tomadas/")), "vídeo de outra duração: só os quadros do vídeo, sem tomadas 3D")
	else:
		var total_shots := Shots.plan(_direction_scenes("film"), profile).size()
		_ck(shots.size() >= 1 and shots.size() < total_shots, "pacote: só as tomadas afetadas (%d de %d)" % [shots.size(), total_shots])
		var complete := true
		for s in shots:
			for f in ["prompt.md", "tomada.json", "inicio.jpg", "fim.jpg"]:
				complete = complete and files.has(s.dir + "/" + f)
			complete = complete and (files.has(s.dir + "/previs.mp4") or Array(files).any(func(p): return String(p).begins_with(s.dir + "/previs_frames/")))
			var prompt := zip.read_file(s.dir + "/prompt.md").get_string_from_utf8()
			complete = complete and TranslationServer.translate("FIX_PROMPT_TITLE") in prompt
		_ck(complete, "pacote: cada tomada afetada tem previs, quadros e o prompt com a correção")
		_ck(Array(files).any(func(f): return String(f).ends_with("video_antes.jpg") or String(f).ends_with("video_depois.jpg")), "pacote: quadros vizinhos do vídeo para a emenda")
		_ck(not files.has("filme/previs.mp4"), "pacote: sem o filme inteiro")
	zip.close()
	corrections.close()
	_ck(not corrections.visible and world.look == "beauty" and not exporting, "fechar volta ao editor")
	print("CORRECAO fim")


# ---------------------------------------------------------------- prova das transições (desktop/CI)
# Grava um filme de duas cenas contínuas e confere os pixels na emenda e no fim.
# Roda com: -- --shot <png> raffi transicao

func _tk(ok: bool, what: String) -> void:
	print(("TRANSICAO ok: " if ok else "TRANSICAO FALHA: ") + what)


## [diferença média entre dois quadros, brilho médio do segundo], de 0 a 255.
func _frame_diff(a: Image, b: Image) -> Array:
	var d := 0.0
	var light := 0.0
	var n := 0
	for y in range(0, a.get_height(), 4):
		for x in range(0, a.get_width(), 4):
			var p := a.get_pixel(x, y)
			var q := b.get_pixel(x, y)
			d += (absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b)) / 3.0
			light += q.get_luminance()
			n += 1
	return [d * 255.0 / n, light * 255.0 / n]


func _transition_checks() -> void:
	_scene_add("after")
	_tk(Continuity.linked(_clips(), 1) and Continuity.jumps(Project.data, 1).is_empty(), "a cena nova continua a anterior sem salto")
	# mexer no fim da cena 1 depois de criar a 2: a 2 tem que acompanhar
	_film_seek(2.0)
	var cam := Project.active_camera()
	var end_key: Dictionary = Project.keys_for(cam.id)[-1]
	end_key.pos = Anim.arr(Anim.v3(end_key.pos) + Vector3(0.8, 0.2, 0.0))
	_changed()
	_tk(Continuity.linked(_clips(), 1) and Continuity.jumps(Project.data, 1).is_empty(), "mudar o fim da cena 1 leva junto o começo da 2")
	await _export("film", false)
	var dir := last_export_dir.path_join("filme_frames")
	var count := DirAccess.get_files_at(dir).size()
	_tk(count == 360, "%d quadros gravados" % count)
	var img := func(i: int) -> Image: return Image.load_from_file(dir.path_join("%05d.png" % i))
	# a cena 2 é toda parada: o primeiro quadro dela tem que ser igual aos seguintes
	var still: Array = _frame_diff(img.call(240), img.call(250))
	_tk(still[0] < 0.3, "primeiro quadro da cena 2 sai completo, com sombras (diferença %.2f)" % still[0])
	var join: Array = _frame_diff(img.call(239), img.call(240))
	var step: Array = _frame_diff(img.call(238), img.call(239))
	_tk(join[0] <= step[0] * 1.5 + 0.6, "a emenda anda como um quadro qualquer (%.2f contra %.2f)" % [join[0], step[0]])
	# Fade no fim do filme: a cena 2 é parada, então qualquer mudança de luz até o último quadro é efeito.
	var worst := 0.0
	for i in range(246, count, 3):
		worst = maxf(worst, _frame_diff(img.call(240), img.call(i))[0])
	_tk(worst < 0.3 and _frame_diff(img.call(359), img.call(359))[1] > 40.0, "o filme termina com a imagem cheia, sem fade (maior diferença %.2f em 255)" % worst)
	# Fade no fim da cena 1: o quadro 240 mostra o mesmo cenário já sem efeito, então o 239 tem que ter a mesma luz.
	var dip: float = join[1] - _frame_diff(img.call(239), img.call(239))[1]
	_tk(absf(dip) < 1.5, "a cena 1 não escurece antes da emenda (diferença de brilho %.2f em 255)" % dip)
	_tk(FileAccess.get_file_as_string(last_export_dir.path_join("roteiro.md")).contains(tr("DIR_CONTINUES") % [1, 1]),
		"o roteiro avisa a IA de vídeo que a cena 2 continua a 1")
	# IA por fora (conector e chat usam os mesmos comandos): a emenda não se desfaz sem ninguém pedir
	_film_seek(9.0)
	var table: String = _ux_el("Mesa").id
	var spot := Anim.v3(_ux_el("Mesa").pos)
	var r: Dictionary = await remote.run("editar_elemento", {"cena": 2, "id": table, "pos": [spot.x + 2.0, spot.y, spot.z]})
	_tk(r.has("error") and Anim.v3(_ux_el("Mesa").pos).distance_to(spot) < 0.001 and Continuity.jumps(Project.data, 1).is_empty(),
		"IA não desloca a Mesa no começo de uma cena contínua")
	r = await remote.run("animar_elemento", {"cena": 2, "id": table, "keyframes": [{"t": 2.0, "pos": [spot.x + 2.0, spot.y, spot.z]}]})
	_tk(not r.has("error") and Continuity.linked(_clips(), 1) and Continuity.jumps(Project.data, 1).is_empty(),
		"IA anima a partir de onde a cena 1 parou")
	print("TRANSICAO fim")


# ---------------------------------------------------------------- prova de gestos (desktop/CI)
# Simula toques de verdade (mesmos eventos que o iPad manda) e confere o resultado.
# Roda com: -- --shot <png> raffi ux

func _ux(ok: bool, what: String) -> void:
	print(("UX ok: " if ok else "UX FALHA: ") + what)


func _ux_touch(target: Callable, index: int, pos: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = index
	ev.pressed = pressed
	ev.position = pos
	target.call(ev)


func _ux_drag(target: Callable, index: int, pos: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = index
	ev.position = pos
	target.call(ev)


## Ponto da área de toque onde um ponto do mundo aparece, na câmera que estiver ativa.
func _ux_screen(wp: Vector3) -> Vector2:
	var sp := sub_viewport.get_camera_3d().unproject_position(wp)
	var r := vp_container.get_global_rect()
	return touch_layer.get_global_transform().affine_inverse() * (r.position + sp * r.size / Vector2(sub_viewport.size))


func _ux_el(title: String) -> Dictionary:
	for el in Project.current_take().elements:
		if el.get("title", "") == title:
			return el
	return {}


func _ux_key(code: Key, shift := false, ctrl := false) -> bool:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	ev.shift_pressed = shift
	ev.ctrl_pressed = ctrl
	var used := _shortcut(ev)
	_history_commit()
	return used


func _ux_checks() -> void:
	for i in 4:
		await get_tree().process_frame
	var vp := _on_viewport_input
	var tl := _on_tl_input
	var cam_id: String = Project.active_camera().id
	# Auto keyframe vem desligado: mover um objeto parado fora do início só muda o lugar dele
	var cesto := _ux_el("Cesto")
	var cesto_pos := Anim.v3(cesto.pos)
	_film_seek(2.0)
	_commit(cesto, {"pos": cesto_pos + Vector3(0.5, 0, 0)})
	_ux(not auto_key and Project.keys_for(cesto.id).is_empty() and Anim.v3(cesto.pos).distance_to(cesto_pos + Vector3(0.5, 0, 0)) < 0.001,
		"Auto keyframe vem desligado: mover o cesto em 2 s não cria keyframe")
	_commit(cesto, {"pos": cesto_pos})
	_film_seek(0.0)
	_history_commit()
	history.reset(Project.data, _history_ctx())
	# teclado do computador
	_ux_key(KEY_E)
	var k_rot: bool = mode == "rotate" and mode_buttons["rotate"].button_pressed
	_ux_key(KEY_W)
	_ux(k_rot and mode == "move" and mode_buttons["move"].button_pressed, "teclado: E e W trocam entre girar e mover")
	_ux_key(KEY_RIGHT)
	_ux_key(KEY_RIGHT, true)
	var k_t := _film_t()
	_ux_key(KEY_HOME)
	_ux(abs(k_t - 1.1) < 0.001 and _film_t() == 0.0, "teclado: seta anda 0,1 s, com Shift 1 s, e Home volta ao começo")
	_select(cesto.id)
	_ux_key(KEY_RIGHT, true)
	_ux_key(KEY_K)
	var k_made: bool = Anim.key_at(Project.keys_for(cesto.id), 1.0) >= 0
	_ux_key(KEY_K, true)
	_ux_key(KEY_ESCAPE)
	_ux(k_made and Project.keys_for(cesto.id).is_empty() and selected_id == "", "teclado: K cria o keyframe, Shift+K apaga e Esc tira a seleção")
	_ux_key(KEY_HOME)
	var k_n: int = Project.current_take().elements.size()
	_select(cesto.id)
	_ux_key(KEY_D, false, true)
	var k_dup: bool = Project.current_take().elements.size() == k_n + 1
	_ux_key(KEY_DELETE)
	_ux_key(KEY_Z, false, true)
	_ux_key(KEY_Z, false, true)
	_ux(k_dup and Project.current_take().elements.size() == k_n, "teclado: Ctrl+D duplica, Delete exclui e Ctrl+Z desfaz")
	_select("")
	_history_commit()
	history.reset(Project.data, _history_ctx())
	auto_key = true   # as provas seguintes usam o Auto keyframe ligado
	_ux(pip_box.visible and pip_viewport.world_3d == sub_viewport.find_world_3d(), "monitor da câmera aparece na vista livre")

	# desfazer e refazer
	var mesa0 := Anim.v3(_ux_el("Mesa").pos)
	_commit(_ux_el("Mesa"), {"pos": mesa0 + Vector3(1, 0, 0)})
	_history_commit()
	_ux(history.can_undo() and Anim.v3(_ux_el("Mesa").pos).distance_to(mesa0) > 0.9, "a mudança entra no histórico")
	_undo()
	_ux(Anim.v3(_ux_el("Mesa").pos).distance_to(mesa0) < 0.001 and history.can_redo(), "desfazer devolve a mesa ao lugar")
	_redo()
	_ux(Anim.v3(_ux_el("Mesa").pos).distance_to(mesa0 + Vector3(1, 0, 0)) < 0.001, "refazer repete a mudança")
	_undo()

	# vista da câmera: câmera parada por padrão
	view_camera = true
	_apply_view()
	for i in 3:
		await get_tree().process_frame
	var c0: Transform3D = world.nodes[cam_id].global_transform
	var center := touch_layer.size * 0.5
	_ux_touch(vp, 0, center, true)
	for i in 8:
		_ux_drag(vp, 0, center + Vector2(15 * (i + 1), 6 * (i + 1)))
	_ux_touch(vp, 0, center + Vector2(120, 48), false)
	_ux(not cam_pilot and world.nodes[cam_id].global_transform.is_equal_approx(c0), "vista da câmera: arrastar no vazio não move a câmera")
	_ux_touch(vp, 0, center + Vector2(-40, 0), true)
	_ux_touch(vp, 1, center + Vector2(40, 0), true)
	for i in 8:
		_ux_drag(vp, 0, center + Vector2(-40 - 10 * (i + 1), 0))
		_ux_drag(vp, 1, center + Vector2(40 + 10 * (i + 1), 0))
	_ux_touch(vp, 0, center + Vector2(-120, 0), false)
	_ux_touch(vp, 1, center + Vector2(120, 0), false)
	_ux(world.nodes[cam_id].global_transform.is_equal_approx(c0), "vista da câmera: pinça com a câmera parada não move a câmera")

	# toque seleciona o objeto; a seta e o arrasto movem o objeto, não a câmera
	var mesa := _ux_el("Mesa")
	var on_mesa := _ux_screen(Anim.v3(mesa.pos) + Vector3(0, 0.74, 0.3))
	_ux_touch(vp, 0, on_mesa, true)
	_ux_touch(vp, 0, on_mesa, false)
	_ux(selected_id == mesa.id, "vista da câmera: toque na mesa seleciona a mesa")
	var o: Vector3 = world.nodes[mesa.id].global_position
	var arrow := _ux_screen(o + Vector3.RIGHT * _gizmo_len(o) * 0.7)
	var dir := (_ux_screen(o + Vector3.RIGHT * _gizmo_len(o)) - _ux_screen(o)).normalized()
	_ux_touch(vp, 0, arrow, true)
	for i in 8:
		_ux_drag(vp, 0, arrow + dir * 8.0 * (i + 1))
	_ux_touch(vp, 0, arrow + dir * 64.0, false)
	var m1 := Anim.v3(_ux_el("Mesa").pos)
	_ux(m1.x - mesa0.x > 0.2 and abs(m1.z - mesa0.z) < 0.001 and world.nodes[cam_id].global_transform.is_equal_approx(c0),
		"vista da câmera: a seta X move a mesa (%.2f m) e a câmera fica parada" % (m1.x - mesa0.x))
	mode = "scale"   # sem setas nem anéis: o arrasto pega o corpo do objeto
	on_mesa = _ux_screen(m1 + Vector3(0, 0.74, 0.3))
	var r0 := Anim.v3(_ux_el("Mesa").scale)
	_ux_touch(vp, 0, on_mesa, true)
	for i in 8:
		_ux_drag(vp, 0, on_mesa + Vector2(0, -6 * (i + 1)))
	_ux_touch(vp, 0, on_mesa + Vector2(0, -48), false)
	_ux(not Anim.v3(_ux_el("Mesa").scale).is_equal_approx(r0), "vista da câmera: arrastar o corpo da mesa no modo Tamanho muda o tamanho")
	mode = "move"

	# "Os dedos movem: Câmera"
	_set_pilot(true)
	_ux(cam_pilot and selected_id == cam_id, "ligar Câmera seleciona a câmera")
	c0 = world.nodes[cam_id].global_transform
	_ux_touch(vp, 0, center, true)
	for i in 8:
		_ux_drag(vp, 0, center + Vector2(10 * (i + 1), 0))
	_ux_touch(vp, 0, center + Vector2(80, 0), false)
	var c1: Transform3D = world.nodes[cam_id].global_transform
	_ux(c1.origin.distance_to(c0.origin) < 0.001 and not c1.basis.is_equal_approx(c0.basis), "movendo a câmera: 1 dedo gira sem tirar do lugar")
	_ux_touch(vp, 0, center + Vector2(-40, 0), true)
	_ux_touch(vp, 1, center + Vector2(40, 0), true)
	for i in 10:
		_ux_drag(vp, 0, center + Vector2(-40 - 10 * (i + 1), 0))
		_ux_drag(vp, 1, center + Vector2(40 + 10 * (i + 1), 0))
	_ux_touch(vp, 0, center + Vector2(-140, 0), false)
	_ux_touch(vp, 1, center + Vector2(140, 0), false)
	var ahead: float = (world.nodes[cam_id].global_position - c1.origin).dot(-c1.basis.z)
	_ux(ahead > 0.3, "movendo a câmera: abrir os dedos avança (%.2f m para frente)" % ahead)

	# a câmera não volta para a posição antiga quando o tempo muda
	_film_seek(4.0)
	for i in 2:
		await get_tree().process_frame
	var p4: Vector3 = world.nodes[cam_id].global_position
	_ux_touch(vp, 0, center, true)
	for i in 4:
		_ux_drag(vp, 0, center + Vector2(6 * (i + 1), 0))
	_ux_touch(vp, 0, center + Vector2(24, 0), false)
	_ux(world.nodes[cam_id].global_position.distance_to(p4) < 0.01, "depois de mudar o tempo, olhar em volta não leva a câmera para a posição antiga")

	# toque rápido de 2 dedos desfaz o último gesto; de 3 refaz
	var keys_now: int = Project.keys_for(cam_id).size()
	_ux_touch(vp, 0, center + Vector2(-30, 0), true)
	_ux_touch(vp, 1, center + Vector2(30, 0), true)
	_ux_touch(vp, 0, center + Vector2(-30, 0), false)
	_ux_touch(vp, 1, center + Vector2(30, 0), false)
	_ux(Project.keys_for(cam_id).size() == keys_now - 1, "toque de 2 dedos desfaz (some o keyframe criado em 4 s)")
	for i in 3:
		_ux_touch(vp, i, center + Vector2(-30 + 30 * i, 0), true)
	for i in 3:
		_ux_touch(vp, i, center + Vector2(-30 + 30 * i, 0), false)
	_ux(Project.keys_for(cam_id).size() == keys_now, "toque de 3 dedos refaz")
	_undo()

	_select(_ux_el("Barco").id)
	_ux(not cam_pilot, "selecionar outro elemento deixa a câmera parada")
	view_camera = false
	_apply_view()
	for i in 3:
		await get_tree().process_frame

	# linha do tempo: pinça
	var y := 10.0
	var x0 := _tl_x0()
	var pps0 := _tl_pps()
	var mid_ft := tl_scroll + 250.0 / pps0
	var ft_before := _film_t()
	_ux_touch(tl, 0, Vector2(x0 + 200, y), true)
	_ux_touch(tl, 1, Vector2(x0 + 300, y), true)
	_ux(is_equal_approx(_film_t(), ft_before), "linha do tempo: encostar dois dedos não move o cursor")
	for i in 10:
		_ux_drag(tl, 0, Vector2(x0 + 200 - 10 * (i + 1), y))
		_ux_drag(tl, 1, Vector2(x0 + 300 + 10 * (i + 1), y))
	_ux_touch(tl, 0, Vector2(x0 + 100, y), false)
	_ux_touch(tl, 1, Vector2(x0 + 400, y), false)
	var pps1 := _tl_pps()
	_ux(pps1 > pps0 * 1.8 and abs(tl_scroll + 250.0 / pps1 - mid_ft) < 0.05, "linha do tempo: abrir os dedos aproxima (%.0f -> %.0f px/s) e o tempo entre os dedos não sai do lugar" % [pps0, pps1])
	_ux_touch(tl, 0, Vector2(x0 + 100, y), true)
	_ux_touch(tl, 1, Vector2(x0 + 500, y), true)
	for i in 18:
		_ux_drag(tl, 0, Vector2(x0 + 100 + 10 * (i + 1), y))
		_ux_drag(tl, 1, Vector2(x0 + 500 - 10 * (i + 1), y))
	_ux_touch(tl, 0, Vector2(x0 + 280, y), false)
	_ux_touch(tl, 1, Vector2(x0 + 320, y), false)
	_ux(_tl_pps() < pps0 * 0.6 and _tl_fx(_seq_total()) < x0 + _tl_area_w() * 0.6, "linha do tempo: fechar os dedos afasta além do filme inteiro (%.0f px/s), sobra espaço à direita" % _tl_pps())

	# esticar pela borda: a borda acompanha o dedo
	var len0 := _clip_len(_cur_clip())
	var yc := TL_RULER_H + TL_CLIP_H * 0.5
	var xe := _tl_fx(_clip_start(sel_clip) + len0)
	var pps := _tl_pps()
	_ux_touch(tl, 0, Vector2(xe - 4, yc), true)
	for i in 10:
		_ux_drag(tl, 0, Vector2(xe - 4 + 10 * (i + 1), yc))
	_ux_touch(tl, 0, Vector2(xe + 96, yc), false)
	_ux(abs(_clip_len(_cur_clip()) - (len0 + 100.0 / pps)) < 0.11 and is_equal_approx(_tl_pps(), pps),
		"linha do tempo: puxar a borda estica a cena (%.1f -> %.1f s) sem mudar a escala" % [len0, _clip_len(_cur_clip())])
	_undo()
	_ux(is_equal_approx(_clip_len(_cur_clip()), len0), "desfazer devolve a duração da cena")

	# toque na régua leva o cursor; bloco + cria a próxima cena
	_ux_touch(tl, 0, Vector2(_tl_fx(2.0), y), true)
	_ux_touch(tl, 0, Vector2(_tl_fx(2.0), y), false)
	_ux(abs(_film_t() - 2.0) < 0.05, "linha do tempo: toque na régua leva o cursor até ali")
	var n := _clips().size()
	var plus := _tl_plus_rect().get_center()
	_ux_touch(tl, 0, plus, true)
	_ux_touch(tl, 0, plus, false)
	_ux(_clips().size() == n + 1 and sel_clip == n, "linha do tempo: o bloco + cria a próxima cena no fim")

	# lista
	var li := outliner._gui_input
	_ux_touch(li, 0, Vector2(60, 200), true)
	for i in 10:
		_ux_drag(li, 0, Vector2(60, 200 - 12 * (i + 1)))
	_ux_touch(li, 0, Vector2(60, 80), false)
	_ux(outliner.scroll > 50.0, "lista: arrastar rola (%.0f px de %.0f)" % [outliner.scroll, outliner.max_scroll()])
	outliner.scroll = 0.0
	var row_y := ElementList.ROW_H * 3.5
	_ux_touch(li, 0, Vector2(60, row_y), true)
	_ux_touch(li, 0, Vector2(60, row_y), false)
	_ux(selected_id == _ux_el("Mesa").id, "lista: toque na linha seleciona")
	_ux_touch(li, 0, Vector2(outliner.size.x - 66, row_y), true)
	_ux_touch(li, 0, Vector2(outliner.size.x - 66, row_y), false)
	_ux(_ux_el("Mesa").get("locked", false), "lista: o cadeado da linha selecionada trava o elemento")
	_ux_touch(li, 0, Vector2(outliner.size.x - 66, row_y), true)
	_ux_touch(li, 0, Vector2(outliner.size.x - 66, row_y), false)
	# olho: esconder e mostrar, por cena
	var eye_id: String = _ux_el("Mesa").id
	_history_commit()
	var eye_n := _clips().size()
	var eye_i := sel_clip
	var eye_at := Vector2(outliner.size.x - 20, row_y)
	_ux_touch(li, 0, eye_at, true)
	_ux_touch(li, 0, eye_at, false)
	var origin: Vector3 = SceneWorld.world_aabb(world.nodes[eye_id]).get_center() + Vector3(0, 3, 0)
	_ux(_is_hidden(eye_id) and not world.nodes[eye_id].is_visible_in_tree() and world.pick(origin, Vector3.DOWN, false) != eye_id, "lista: um toque no olho esconde, e o toque na cena não pega o escondido")
	_history_commit()
	_scrub((float(_cur_clip()["in"]) + float(_cur_clip().out)) * 0.5)
	_seq_split()
	_history_commit()
	_toggle_hidden(eye_id)
	_history_commit()
	var here: bool = world.nodes[eye_id].visible
	_enter_clip(eye_i)
	_scrub(float(_cur_clip()["in"]))
	var there: bool = world.nodes[eye_id].visible
	_ux(_clips().size() == eye_n + 1 and here and not there, "esconder vale por cena, mesmo quando as duas saíram de um corte")
	_undo()
	_undo()
	_undo()
	_ux(_clips().size() == eye_n and not _is_hidden(eye_id) and world.nodes[eye_id].visible, "Desfazer mostra de novo o que foi escondido")
	_select(eye_id)
	var pivot0 := orbit.pivot
	row_y = ElementList.ROW_H * 7.5
	for i in 2:
		_ux_touch(li, 0, Vector2(60, row_y), true)
		_ux_touch(li, 0, Vector2(60, row_y), false)
	await get_tree().create_timer(0.6).timeout
	_ux(selected_id == _ux_el("Barco").id and orbit.pivot.distance_to(pivot0) > 1.0, "lista: toque duplo leva a vista até o barco")

	# encurtar a cena pela borda comprime os keyframes junto
	_film_seek(1.0)
	_tl_fit()
	var rc := _cur_clip()
	var rkeys: Array = Project.keys_for(cam_id)
	var rt0 := []
	for k in rkeys:
		rt0.append(float(k.t))
	var rlen := _clip_len(rc)
	xe = _tl_fx(_clip_start(sel_clip) + rlen)
	pps = _tl_pps()
	var cut: float = rlen * 0.5 * pps
	_ux_touch(tl, 0, Vector2(xe - 4, yc), true)
	for i in 10:
		_ux_drag(tl, 0, Vector2(xe - 4 - cut * (i + 1) / 10.0, yc))
	_ux_touch(tl, 0, Vector2(xe - 4 - cut, yc), false)
	var rnew := _clip_len(rc)
	var rok: bool = rkeys.size() >= 2 and abs(rnew - rlen * 0.5) < 0.11
	for i in rkeys.size():
		if abs(float(rkeys[i].t) - Anim.retime(rt0[i], float(rc["in"]), float(rc["in"]) + rlen, float(rc.out))) > 0.011:
			rok = false
	_ux(rok and abs(float(rkeys[-1].t) - float(rc.out)) < 0.011,
		"linha do tempo: encurtar a cena (%.1f -> %.1f s) comprime os keyframes (o último foi de %.1f para %.2f s)" % [rlen, rnew, rt0[-1], float(rkeys[-1].t)])
	_undo()
	_ux(is_equal_approx(_clip_len(_cur_clip()), rlen) and is_equal_approx(float(Project.keys_for(cam_id)[-1].t), rt0[-1]), "desfazer devolve a cena e os keyframes")
	var xs := _tl_fx(_clip_start(sel_clip))
	_ux_touch(tl, 0, Vector2(xs + 4, yc), true)
	for i in 10:
		_ux_drag(tl, 0, Vector2(xs + 4 + 8 * (i + 1), yc))
	_ux_touch(tl, 0, Vector2(xs + 84, yc), false)
	_ux(_clip_len(_cur_clip()) < rlen - 0.05 and abs(float(Project.keys_for(cam_id)[-1].t) - float(_cur_clip().out)) < 0.011, "linha do tempo: a borda da esquerda também encurta e comprime")
	_undo()

	# vista livre: a pinça aproxima em direção ao ponto entre os dedos
	orbit.pivot = Vector3(0, 0.8, 0)
	orbit.distance = 30.0
	for i in 2:
		await get_tree().process_frame
	var off := center + Vector2(220, 120)
	var under: Vector3 = _ground_hit(off, 0.0)
	_ux_touch(vp, 0, off + Vector2(-40, 0), true)
	_ux_touch(vp, 1, off + Vector2(40, 0), true)
	for i in 12:
		_ux_drag(vp, 0, off + Vector2(-40 - 8 * (i + 1), 0))
		_ux_drag(vp, 1, off + Vector2(40 + 8 * (i + 1), 0))
	_ux_touch(vp, 0, off + Vector2(-136, 0), false)
	_ux_touch(vp, 1, off + Vector2(136, 0), false)
	for i in 2:
		await get_tree().process_frame
	var under_px := _ux_screen(under).distance_to(off)
	_ux(orbit.distance < 12.0 and under_px < 15.0, "vista livre: abrir os dedos aproxima (30 -> %.1f m) e o ponto entre os dedos fica no lugar (%.1f px)" % [orbit.distance, under_px])
	_ux_touch(vp, 0, off + Vector2(-136, 0), true)
	_ux_touch(vp, 1, off + Vector2(136, 0), true)
	for i in 12:
		_ux_drag(vp, 0, off + Vector2(-136 + 8 * (i + 1), 0))
		_ux_drag(vp, 1, off + Vector2(136 - 8 * (i + 1), 0))
	_ux_touch(vp, 0, off + Vector2(-40, 0), false)
	_ux_touch(vp, 1, off + Vector2(40, 0), false)
	_ux(orbit.distance > 25.0, "vista livre: fechar os dedos afasta (volta a %.1f m)" % orbit.distance)
	# botões de zoom (segurar) e alcance para cenas grandes
	var d0 := orbit.distance
	nav_zoom_dir = 1
	await get_tree().create_timer(0.5).timeout
	nav_zoom_dir = 0
	var d1 := orbit.distance
	nav_zoom_dir = -1
	await get_tree().create_timer(0.3).timeout
	nav_zoom_dir = 0
	_ux(d1 > d0 * 1.3 and orbit.distance < d1 * 0.9, "vista livre: segurar − afasta (%.0f -> %.0f m) e segurar + aproxima (%.0f m)" % [d0, d1, orbit.distance])
	orbit.zoom(1000.0)
	_ux(orbit.distance > 300.0, "vista livre: dá para afastar até %.0f m (antes parava em 80)" % orbit.distance)
	orbit.distance = 30.0
	# "Mover a vista": um dedo desliza em vez de girar
	pan_button.button_pressed = true
	nav_pan = true
	var yaw0 := orbit.yaw
	var pv0 := orbit.pivot
	var empty := Vector2(touch_layer.size.x * 0.5, 30)
	_ux_touch(vp, 0, empty, true)
	for i in 8:
		_ux_drag(vp, 0, empty + Vector2(12 * (i + 1), 0))
	_ux_touch(vp, 0, empty + Vector2(96, 0), false)
	_ux(is_equal_approx(orbit.yaw, yaw0) and orbit.pivot.distance_to(pv0) > 1.0, "vista livre: com Mover a vista ligado, um dedo desliza a vista (%.1f m) sem girar" % orbit.pivot.distance_to(pv0))
	pan_button.button_pressed = false
	nav_pan = false

	# campo do pedido à IA: botões andam com o cursor
	_open_ai()
	ai_panel.prompt_edit.text = "peixe azul\ncom listras"
	ai_panel.prompt_edit.set_caret_line(1)
	ai_panel.prompt_edit.set_caret_column(3)
	ai_panel.caret_bar.move(-1)
	var cok: bool = ai_panel.prompt_edit.get_caret_column() == 2
	ai_panel.caret_bar.move(-3)
	cok = cok and ai_panel.prompt_edit.get_caret_line() == 0 and ai_panel.prompt_edit.get_caret_column() == 10
	ai_panel.caret_bar.move(1000)
	cok = cok and ai_panel.prompt_edit.get_caret_line() == 1 and ai_panel.prompt_edit.get_caret_column() == 11
	ai_panel.caret_bar.hold(-1)
	await get_tree().create_timer(0.7).timeout
	ai_panel.caret_bar.release()
	_ux(cok and ai_panel.prompt_edit.get_caret_column() < 10, "pedido à IA: os botões andam com o cursor, passam de linha e segurar repete (coluna %d)" % ai_panel.prompt_edit.get_caret_column())
	ai_panel.prompt_edit.text = ""
	ai_panel.hide()

	# arquivo de projeto: salvar cópia, mexer, abrir a cópia de volta
	var barco := _ux_el("Barco")
	var cor0 := String(barco.color)
	var n_el: int = Project.current_take().elements.size()
	var copy_path := _save_copy()
	_ux(copy_path != "" and FileAccess.file_exists(copy_path) and ProjectFile.list().any(func(f): return f.path == copy_path), "arquivo: Salvar cópia cria %s na pasta Projetos" % copy_path.get_file())
	barco.color = "#123456"
	_changed()
	_history_commit()
	var bad := ProjectFile.DIR + "/quebrado.cenaria"
	var bf := FileAccess.open(bad, FileAccess.WRITE)
	bf.store_string("isto não é um projeto")
	bf.close()
	var bad_err := _open_project_file(bad)
	_ux(bad_err != "" and _ux_el("Barco").color == "#123456", "arquivo: abrir um arquivo estragado é recusado e o projeto atual não muda")
	var open_err := _open_project_file(copy_path)
	_ux(open_err == "" and _ux_el("Barco").color == cor0 and Project.current_take().elements.size() == n_el, "arquivo: abrir a cópia traz o projeto como estava quando foi salvo")
	_ux(history.steps[history.index].label[0] == "HIST_PROJECT", "arquivo: abrir projeto aparece no histórico como Abrir")
	_undo()
	_ux(_ux_el("Barco").color == "#123456", "arquivo: Desfazer volta ao projeto que estava aberto antes")
	# outro aparelho: exportar para uma pasta qualquer e importar de lá
	var away := "user://exportado-teste"
	_ux(_write_export(copy_path, away) and FileAccess.file_exists(away + ".cenaria"), "arquivo: exportar grava o .cenaria na pasta escolhida")
	var before := ProjectFile.list().filter(func(f): return not f.auto).map(func(f): return f.path)
	var imp_err := _import_project_file(away + ".cenaria")
	var imported := ProjectFile.list().filter(func(f): return not f.auto and not f.path in before)
	_ux(imp_err == "" and imported.size() == 1 and _ux_el("Barco").color == cor0, "arquivo: importar abre o projeto e guarda uma cópia em Projetos")
	_undo()
	DirAccess.remove_absolute(away + ".cenaria")
	for f in imported:
		DirAccess.remove_absolute(f.path)
	DirAccess.remove_absolute(bad)
	DirAccess.remove_absolute(copy_path)

	# anotações para a IA: comentário no keyframe, ficha do elemento e legenda de direção
	_film_seek(4.0)
	var crab := _ux_el("Caranguejo 1")
	_select(crab.id)
	_open_notes()
	_ux(notes_panel.visible and notes_panel.key_edit.visible and notes_panel.key_edit.text.contains("percebeu o barco"),
		"anotações: abre no keyframe do caranguejo em 4 s, com o comentário que já existe")
	notes_panel.key_edit.text = "vira de repente para o mar"
	notes_panel.key_edit.text_changed.emit()
	notes_panel.desc_edit.text = "caranguejo vermelho pequeno"
	notes_panel.desc_edit.text_changed.emit()
	notes_panel.never_edit.text = "garras gigantes\nolhos humanos"
	notes_panel.never_edit.text_changed.emit()
	notes_panel.hide()
	await get_tree().process_frame
	_history_commit()
	var ckeys := Project.keys_for(crab.id)
	_ux(ckeys[Anim.key_at(ckeys, 4.0)].note == "vira de repente para o mar" and Project.data.cast[crab.id].desc == "caranguejo vermelho pequeno"
		and history.steps[history.index].label == ["HIST_NOTE", "Caranguejo 1"], "anotações: o texto fica na chave e na ficha, e entra no histórico")
	_ux(caption_box.visible and caption_label.text.contains("vira de repente para o mar"), "legenda de direção aparece no instante do comentário")
	_commit(crab, {"rot": Vector3(0, 170, 0)})
	_ux(Direction.note_of(ckeys[Anim.key_at(ckeys, 4.0)]) == "vira de repente para o mar", "mexer no objeto naquele instante regrava a chave e o comentário continua")
	_film_seek(1.0)
	_ux(not caption_box.visible, "a legenda some fora do instante comentado")
	var mesa_n := _ux_el("Mesa")
	_select(mesa_n.id)
	_film_seek(2.0)
	_open_notes()
	_ux(not notes_panel.key_edit.visible and notes_panel.no_key_box.visible, "anotações: sem keyframe em 2 s, o painel oferece criar")
	notes_panel.make_key.emit()
	_ux(Anim.key_at(Project.keys_for(mesa_n.id), 2.0) >= 0 and notes_panel.key_edit.visible, "anotações: Criar keyframe aqui abre o campo de comentário")
	notes_panel.key_edit.text = "a mesa treme com a chegada do barco"
	notes_panel.key_edit.text_changed.emit()
	notes_panel.hide()
	await get_tree().process_frame
	_open_script()
	_ux(script_panel.visible and script_panel.scene_edits.size() == _clips().size() and script_panel.notes_box.get_child_count() >= 3,
		"roteiro: o painel traz um campo por cena (%d) e a lista dos comentários (%d)" % [script_panel.scene_edits.size(), script_panel.notes_box.get_child_count()])
	script_panel.style_edit.text = "Desenho 2D de teste"
	script_panel.style_edit.text_changed.emit()
	script_panel.scene_edits[0].text = "abertura de teste"
	script_panel.scene_edits[0].text_changed.emit()
	var script_text := _copy_script()
	_ux(script_text.contains("vira de repente para o mar") and script_text.contains("Desenho 2D de teste") and script_text.contains("garras gigantes; olhos humanos")
		and script_text.contains("abertura de teste") and script_text.contains("a mesa treme"), "roteiro copiado traz as regras do filme, a cena, a ficha e os comentários")
	script_panel.jump.emit(4.0)
	_ux(not script_panel.visible and abs(_film_t() - 4.0) < 0.01, "roteiro: toque num comentário leva o cursor até ele")
	await get_tree().process_frame
	_history_commit()

	# histórico em lista e volta ao começo
	_fill_history_menu()
	var labels := []
	for s in history.steps:
		labels.append(_hist_text(s.label))
	print("UX histórico: ", " | ".join(labels))
	_history_goto(0)
	_ux(_clips().size() == 1 and Anim.v3(_ux_el("Mesa").pos).distance_to(mesa0) < 0.001, "histórico: voltar ao primeiro passo desfaz tudo")
	print("UX fim")


## Prova do chat contra a API de mentira (tests/fake_claude.py), pela tela: escreve, envia, espera.
func _chat_checks(base: String) -> void:
	var ok := func(v: bool, what: String): print("CHAT ok: " if v else "CHAT FALHA: ", what)
	Secrets.write("claude_key", "chave-ruim")
	_toggle_chat()
	var p := chat_panel
	p.model_select.select(0)
	p._pick_model(0)
	p.chat.api_base = base
	var texts := func() -> String:
		var out := ""
		for c in p.log_box.find_children("*", "Label", true, false):
			out += c.text + "\n"
		return out
	ok.call(p.visible and not inspector_panel.visible and p.talk_box.visible, "abre no lugar das propriedades")
	p.input.text = "boia"
	p._press_send()
	await p.chat.ended
	ok.call(tr("AI_BAD_KEY") in texts.call() and p.input.text == "boia" and p.chat.is_empty(), "chave errada: avisa e devolve o texto")
	p.key_edit.text = " chave-boa "
	p._save_key()
	var before: int = Project.current_take().elements.size()
	p._press_send()
	ok.call(p.send_button.text == tr("CHAT_STOP"), "enquanto trabalha, o botão vira Parar")
	await p.chat.ended
	var t: String = texts.call()
	ok.call("Vou olhar a cena." in t and "criei uma boia \"vermelha\"" in t, "mostra o que o Claude disse (depois de esperar a sobrecarga)")
	ok.call(Project.current_take().elements.size() == before + 1 and Project.current_take().elements[-1].title == "Boia", "o objeto entrou na cena")
	ok.call("ver projeto · ver imagem" in t and "apagar elemento ✗" in t, "mostra as ações, com a que falhou marcada")
	ok.call(p.chat.cost() > 0.05 and "US$" in p.status.text, "estima o gasto: " + p.status.text)
	p.input.text = "mais uma"
	p._press_send()
	await p.chat.ended
	ok.call("Entendi." in texts.call(), "a conversa continua e a API aceita o histórico")
	p.input.text = "corta"
	p._press_send()
	await p.chat.ended
	ok.call(_clips().size() >= 1 and "não executei" in texts.call() and not "apagar cena" in texts.call(), "resposta cortada não executa ação pela metade")
	p.input.text = "lento"
	p._press_send()
	await get_tree().create_timer(1.0).timeout
	var t0 := Time.get_ticks_msec()
	p._press_send()
	if p.chat.busy:
		await p.chat.ended
	ok.call(Time.get_ticks_msec() - t0 < 2000 and tr("CHAT_STOPPED") in texts.call(), "Parar interrompe na hora (%d ms)" % (Time.get_ticks_msec() - t0))
	p.input.text = "depois de parar"
	p._press_send()
	await p.chat.ended
	ok.call(not p.chat.busy and texts.call().count("Entendi.") == 2, "depois de parar, dá para continuar")
	p.input.text = "recusa"
	p._press_send()
	await p.chat.ended
	ok.call(tr("CHAT_REFUSED") in texts.call(), "recusa vira aviso")
	_undo()
	ok.call(Project.current_take().elements.size() == before, "Desfazer tira o objeto que o Claude criou")
	_redo()
	p.input.text = ""
	Secrets.write("claude_key", "")
	print("CHAT fim")
