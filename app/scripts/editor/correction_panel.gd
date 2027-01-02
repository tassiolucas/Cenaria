class_name CorrectionPanel
extends PanelContainer
## Tela de correções: o filme que a IA gerou ao lado da prévia 3D. A pessoa pausa no erro, marca a
## área do quadro, escreve a correção e exporta o pacote. O vídeo é mostrado quadro a quadro
## (VideoFrames); as marcas ficam no projeto (Corrections).

var editor   # o editor (editor_main.gd): filme 3D, histórico e exportação

var t := 0.0
var playing := false
var busy := false
var editing_id := ""
var draft_area := Rect2()    # em frações do quadro
var draft_end := -1.0        # < 0: a correção vale para um instante só

var frame_count := 0
var frame_index := -1
var texture: ImageTexture

var name_label: Label
var status: Label
var canvas: Control
var marks: Control
var slider: HSlider
var time_label: Label
var play_button: Button
var previs_button: Button
var previs_box: Control
var previs_aspect: AspectRatioContainer
var previs_view: TextureRect
var previs_viewport: SubViewport
var previs_cam: Camera3D
var previs_note: Label
var start_label: Label
var end_button: Button
var area_label: Label
var type_select: OptionButton
var text_edit: TextEdit
var save_button: Button
var cancel_button: Button
var list_box: VBoxContainer
var export_button: MenuButton
var import_button: Button
var _dragging := false
var _drag_from := Vector2.ZERO
var _updating := false


func _init(host) -> void:
	editor = host
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("#16181d")
	bg.set_content_margin_all(12)
	add_theme_stylebox_override("panel", bg)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	add_child(root)
	root.add_child(_build_head())
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	root.add_child(body)
	body.add_child(_build_player())
	body.add_child(_build_side())
	visible = false


func _button(text: String, cb: Callable, icon := "") -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(48, 48)
	b.focus_mode = Control.FOCUS_NONE
	if icon != "":
		b.icon = Icons.tex(icon)
		if text == "":
			b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.pressed.connect(cb)
	return b


func _label(text: String, size := 17, color := Color("#d7dbe0")) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _build_head() -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	h.add_child(_label(tr("FIX_TITLE"), 22))
	name_label = _label("", 15, Color("#9aa5b1"))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	h.add_child(name_label)
	import_button = _button(tr("FIX_IMPORT"), func(): editor._pick_video(), "folder")
	h.add_child(import_button)
	export_button = MenuButton.new()
	export_button.text = tr("FIX_EXPORT")
	export_button.flat = false
	export_button.custom_minimum_size = Vector2(48, 48)
	var pm := export_button.get_popup()
	pm.add_theme_font_size_override("font_size", 19)
	var profiles := Shots.profiles()
	for i in profiles.size():
		pm.add_item(tr("FIX_EXPORT_FOR") % (profiles[i].name if profiles[i].name != "" else tr("ZIP_GENERIC")), i)
	pm.id_pressed.connect(func(id): editor._export_corrections(Shots.profiles()[id]))
	h.add_child(export_button)
	h.add_child(_button(tr("FIX_CLOSE"), close, "close"))
	return h


func _build_player() -> Control:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)
	var views := HBoxContainer.new()
	views.size_flags_vertical = Control.SIZE_EXPAND_FILL
	views.add_theme_constant_override("separation", 10)
	v.add_child(views)
	canvas = Control.new()
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.clip_contents = true
	canvas.draw.connect(_draw_canvas)
	canvas.gui_input.connect(_canvas_input)
	views.add_child(canvas)
	previs_box = VBoxContainer.new()
	previs_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	previs_note = _label(tr("FIX_PREVIS"), 14, Color("#9aa5b1"))
	previs_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	previs_box.add_child(previs_note)
	previs_aspect = AspectRatioContainer.new()
	previs_aspect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	previs_box.add_child(previs_aspect)
	previs_view = TextureRect.new()
	previs_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	previs_aspect.add_child(previs_view)
	previs_viewport = SubViewport.new()
	previs_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	previs_viewport.msaa_3d = Viewport.MSAA_2X
	previs_box.add_child(previs_viewport)
	previs_cam = Camera3D.new()
	previs_viewport.add_child(previs_cam)
	previs_view.texture = previs_viewport.get_texture()
	views.add_child(previs_box)
	marks = Control.new()
	marks.custom_minimum_size = Vector2(0, 14)
	marks.draw.connect(_draw_marks)
	v.add_child(marks)
	slider = HSlider.new()
	slider.custom_minimum_size = Vector2(0, 34)
	slider.focus_mode = Control.FOCUS_NONE
	slider.value_changed.connect(func(value):
		if not _updating:
			_stop()
			seek(value))
	v.add_child(slider)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	play_button = _button("", toggle_play, "play")
	row.add_child(play_button)
	row.add_child(_button("", func(): step(-1), "caret_l"))
	row.add_child(_button("", func(): step(1), "caret_r"))
	time_label = _label("", 18)
	time_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(time_label)
	status = _label("", 15, Icons.YELLOW)
	row.add_child(status)
	previs_button = _button(tr("FIX_SHOW_PREVIS"), func(): _apply_previs(), "camera")
	previs_button.toggle_mode = true
	previs_button.button_pressed = true
	row.add_child(previs_button)
	return v


func _build_side() -> Control:
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(340, 0)
	v.add_theme_constant_override("separation", 6)
	start_label = _label("", 19)
	v.add_child(start_label)
	end_button = _button("", _toggle_end)
	v.add_child(end_button)
	area_label = _label("", 14, Color("#9aa5b1"))
	area_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	area_label.custom_minimum_size = Vector2(340, 0)
	v.add_child(area_label)
	type_select = OptionButton.new()
	type_select.custom_minimum_size = Vector2(0, 48)
	type_select.focus_mode = Control.FOCUS_NONE
	for k in Corrections.TYPES:
		type_select.add_item(tr("FIX_TYPE_" + k))
	type_select.item_selected.connect(func(_i): _refresh_form())
	v.add_child(type_select)
	text_edit = TextEdit.new()
	text_edit.placeholder_text = tr("FIX_HINT")
	text_edit.custom_minimum_size = Vector2(0, 130)
	text_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	text_edit.text_changed.connect(_refresh_form)
	v.add_child(text_edit)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	save_button = _button("", save_item)
	save_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(save_button)
	cancel_button = _button(tr("FIX_CANCEL"), func(): clear_form())
	row.add_child(cancel_button)
	v.add_child(HSeparator.new())
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	list_box = VBoxContainer.new()
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_box.add_theme_constant_override("separation", 6)
	sc.add_child(list_box)
	return v


# ---------------------------------------------------------------- abrir e fechar

func open() -> void:
	visible = true
	previs_viewport.world_3d = editor.sub_viewport.find_world_3d()
	previs_cam.current = true
	reload()


func close() -> void:
	if busy:
		return
	_stop()
	visible = false
	previs_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	editor._corrections_closed(t if has_video() else -1.0)


func video() -> Dictionary:
	return Corrections.video(Project.data)


func frames_dir() -> String:
	return Corrections.DIR + "/" + String(video().get("id", "")).get_file() + "/quadros"


func has_video() -> bool:
	return frame_count > 0


func duration() -> float:
	return float(frame_count) / Corrections.REVIEW_FPS


## Lê de novo o que está no projeto (ao abrir, depois de importar ou de desfazer).
func reload() -> void:
	var info := video()
	frame_count = VideoFrames.count(frames_dir()) if not info.is_empty() else 0
	frame_index = -1
	texture = null
	name_label.text = "" if info.is_empty() else "%s · %s" % [info.name, Direction.timecode(float(info.duration))]
	status.text = "" if has_video() else (tr("FIX_NO_VIDEO") if info.is_empty() else tr("FIX_VIDEO_GONE"))
	slider.max_value = max(duration() - 1.0 / Corrections.REVIEW_FPS, 0.0)
	slider.step = 1.0 / Corrections.REVIEW_FPS
	clear_form()
	_apply_previs()
	seek(min(t, slider.max_value))
	_refresh_list()


func _apply_previs() -> void:
	var on := previs_button.button_pressed
	previs_box.visible = on
	previs_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on and visible else SubViewport.UPDATE_DISABLED
	var size := Recorder.output_size(Corrections.aspect_of(int(video().get("width", 0)), int(video().get("height", 0)), editor.aspect), 720)
	previs_viewport.size = size
	previs_aspect.ratio = float(size.x) / size.y
	var aligned := Corrections.matches(float(video().get("duration", 0.0)), editor._seq_total())
	previs_note.text = tr("FIX_PREVIS") if aligned or video().is_empty() else tr("FIX_MISMATCH") % [Direction.timecode(editor._seq_total())]
	if on:
		_sync_previs()


func _sync_previs() -> void:
	if previs_box.visible and not editor.exporting:
		editor._film_seek(t)
		editor.world.set_gizmos_visible(false)
		_follow_camera()


func _follow_camera() -> void:
	var cam: Camera3D = editor.world.cams.get(Project.active_camera().get("id", ""))
	if cam != null:
		previs_cam.global_transform = cam.global_transform
		previs_cam.fov = cam.fov


# ---------------------------------------------------------------- tocar

func seek(value: float) -> void:
	t = clamp(value, 0.0, max(duration() - 1.0 / Corrections.REVIEW_FPS, 0.0))
	if has_video():
		var i := clampi(int(floor(t * Corrections.REVIEW_FPS + 0.001)), 0, frame_count - 1)
		if i != frame_index:
			frame_index = i
			var img := Image.load_from_file(VideoFrames.frame_path(frames_dir(), i))
			if img != null:
				if texture != null and Vector2i(texture.get_size()) == img.get_size():
					texture.update(img)
				else:
					texture = ImageTexture.create_from_image(img)
	_updating = true
	slider.value = t
	_updating = false
	time_label.text = "%s / %s" % [Direction.timecode(t), Direction.timecode(duration())]
	_sync_previs()
	_refresh_form()
	canvas.queue_redraw()
	marks.queue_redraw()


func toggle_play() -> void:
	if not has_video():
		return
	playing = not playing
	play_button.icon = Icons.tex("pause" if playing else "play")
	if playing and t >= slider.max_value - 0.01:
		seek(0.0)


func _stop() -> void:
	playing = false
	play_button.icon = Icons.tex("play")


func step(frames: int) -> void:
	_stop()
	seek((frame_index + frames + 0.5) / Corrections.REVIEW_FPS)


func _process(delta: float) -> void:
	if not visible:
		return
	if playing:
		var next := t + delta
		if next >= slider.max_value:
			_stop()
			next = slider.max_value
		seek(next)
	if previs_box.visible and not editor.exporting:
		_follow_camera()


# ---------------------------------------------------------------- quadro e área marcada

## Onde o quadro do vídeo está desenhado dentro da tela (proporção mantida).
func picture_rect() -> Rect2:
	if texture == null:
		return Rect2()
	var src := texture.get_size()
	var k: float = min(canvas.size.x / src.x, canvas.size.y / src.y)
	return Rect2((canvas.size - src * k) * 0.5, src * k)


func _draw_canvas() -> void:
	canvas.draw_rect(Rect2(Vector2.ZERO, canvas.size), Color("#0d0e11"))
	var r := picture_rect()
	if texture == null:
		return
	canvas.draw_texture_rect(texture, r, false)
	var list := Corrections.items(Project.data)
	for i in list.size():
		var item: Dictionary = list[i]
		if item.id != editing_id and item.area.size() == 4 and t >= float(item.start) - 0.05 and t <= float(item.end) + 0.05:
			var a := Rect2(r.position + Vector2(item.area[0], item.area[1]) * r.size, Vector2(item.area[2], item.area[3]) * r.size)
			canvas.draw_rect(a, Icons.BLUE, false, 2.0)
			canvas.draw_string(get_theme_default_font(), a.position + Vector2(4, 18), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Icons.BLUE)
	if draft_area.size.x > 0.0:
		canvas.draw_rect(Rect2(r.position + draft_area.position * r.size, draft_area.size * r.size), Color("#ff2d2d"), false, 3.0)


func _canvas_input(event: InputEvent) -> void:
	var r := picture_rect()
	if r.size.x <= 0.0:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_stop()
			_dragging = true
			_drag_from = ((event.position - r.position) / r.size).clamp(Vector2.ZERO, Vector2.ONE)
			draft_area = Rect2()
		elif _dragging:
			_dragging = false
			# um toque sem arrastar limpa a marca (o quadro inteiro)
			if draft_area.size.x < 0.02 or draft_area.size.y < 0.02:
				draft_area = Rect2()
		_refresh_form()
		canvas.queue_redraw()
		canvas.accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var to: Vector2 = ((event.position - r.position) / r.size).clamp(Vector2.ZERO, Vector2.ONE)
		draft_area = Rect2(_drag_from, to - _drag_from).abs()
		canvas.queue_redraw()
		canvas.accept_event()


func _draw_marks() -> void:
	var total := duration()
	if total <= 0.0:
		return
	var list := Corrections.items(Project.data)
	for item in list:
		var x := float(item.start) / total * marks.size.x
		var w: float = max((float(item.end) - float(item.start)) / total * marks.size.x, 5.0)
		marks.draw_rect(Rect2(x - 2, 2, w, 10), Color("#ff2d2d") if item.id == editing_id else Icons.BLUE)


# ---------------------------------------------------------------- lista e formulário

func _start_time() -> float:
	for item in Corrections.items(Project.data):
		if item.id == editing_id:
			return float(item.start)
	return t if draft_end < 0.0 else _pinned_start


var _pinned_start := 0.0


## "Vale até aqui": o começo fica no instante em que o botão foi usado pela primeira vez.
func _toggle_end() -> void:
	if draft_end >= 0.0:
		draft_end = -1.0
		_pinned_start = t
	else:
		_pinned_start = t
		draft_end = t
	_refresh_form()


func _refresh_form() -> void:
	if draft_end >= 0.0 and playing:
		draft_end = max(t, _pinned_start)
	elif draft_end >= 0.0 and editing_id == "" and t > _pinned_start:
		draft_end = t
	var start := _start_time()
	if draft_end >= 0.0:
		start_label.text = "%s–%s" % [Direction.timecode(start), Direction.timecode(max(draft_end, start))]
	else:
		start_label.text = tr("FIX_AT") % Direction.timecode(start)
	end_button.text = tr("FIX_ONE_INSTANT") if draft_end >= 0.0 else tr("FIX_RANGE")
	var area := [] if draft_area.size.x <= 0.0 else [draft_area.position.x, draft_area.position.y, draft_area.size.x, draft_area.size.y]
	area_label.text = tr("FIX_DRAG") if area.is_empty() else Corrections.area_text(area)
	save_button.text = tr("FIX_SAVE") if editing_id != "" else tr("FIX_ADD")
	save_button.disabled = not has_video() or text_edit.text.strip_edges() == ""
	cancel_button.visible = editing_id != "" or text_edit.text != "" or draft_end >= 0.0 or draft_area.size.x > 0.0
	export_button.disabled = busy or Corrections.items(Project.data).is_empty() or not has_video()
	import_button.disabled = busy


func clear_form() -> void:
	editing_id = ""
	draft_end = -1.0
	draft_area = Rect2()
	text_edit.text = ""
	_refresh_form()
	canvas.queue_redraw()
	marks.queue_redraw()


func save_item() -> void:
	var text := text_edit.text.strip_edges()
	if text == "" or not has_video():
		return
	var start := _start_time()
	var end := start if draft_end < 0.0 else maxf(draft_end, start)
	if editing_id != "":
		Corrections.remove(Project.data, editing_id)
	Corrections.add(Project.data, Project.uid(), start, end, Corrections.TYPES[type_select.selected], text, draft_area)
	text_edit.release_focus()
	clear_form()
	_refresh_list()
	editor._changed()


func edit_item(id: String) -> void:
	for item in Corrections.items(Project.data):
		if item.id != id:
			continue
		_stop()
		clear_form()
		seek(float(item.start) + 0.001)
		editing_id = id
		draft_end = float(item.end) if float(item.end) > float(item.start) else -1.0
		_pinned_start = float(item.start)
		if item.area.size() == 4:
			draft_area = Rect2(item.area[0], item.area[1], item.area[2], item.area[3])
		type_select.select(Corrections.TYPES.find(item.type))
		text_edit.text = item.text
		_refresh_form()
		canvas.queue_redraw()
		marks.queue_redraw()


func _refresh_list() -> void:
	for c in list_box.get_children():
		c.queue_free()
	var list := Corrections.items(Project.data)
	if list.is_empty():
		var empty := _label(tr("FIX_EMPTY"), 15, Color("#9aa5b1"))
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.custom_minimum_size = Vector2(330, 0)
		list_box.add_child(empty)
	for i in list.size():
		var item: Dictionary = list[i]
		var id: String = item.id
		var row := HBoxContainer.new()
		var b := _button("%d. %s · %s" % [i + 1, Corrections.range_text(item), item.text.replace("\n", " ")], func(): edit_item(id))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		row.add_child(b)
		if item.type == "scene":
			# posição, câmera e tempo se acertam na cena 3D, neste instante
			row.add_child(_button("", func(): t = float(item.start); close(), "target"))
		row.add_child(_button("", func():
			Corrections.remove(Project.data, id)
			clear_form()
			_refresh_list()
			editor._changed(), "trash"))
		list_box.add_child(row)
	_refresh_form()
