class_name ElementList
extends Control
## Lista dos elementos da cena, feita para o dedo: rola arrastando (com inércia), linhas altas,
## olho e cadeado por linha e toque duplo para levar a vista até o elemento.
## Só desenha e avisa por sinais; quem decide o que fazer é o editor.

signal picked(id: String)
signal lock_pressed(id: String)
signal eye_pressed(id: String)
signal double_tapped(id: String)

const ROW_H := 46.0
const EYE_W := 46.0        # olho: esconde o elemento nesta cena
const LOCK_W := 40.0       # cadeado, à esquerda do olho
const ACCENT := Color("#e07a5f")

var rows: Array = []      # {id, title, icon: Texture2D, locked: bool, can_lock: bool, can_hide: bool, hidden: bool}
var selected_id := ""
var scroll := 0.0

var _finger := -1
var _start := Vector2.ZERO
var _start_scroll := 0.0
var _dragging := false
var _velocity := 0.0
var _last_tap_id := ""
var _last_tap_ms := 0


func _init() -> void:
	clip_contents = true
	focus_mode = Control.FOCUS_NONE


func set_rows(new_rows: Array, sel: String) -> void:
	rows = new_rows
	selected_id = sel
	scroll = clamp(scroll, 0.0, max_scroll())
	queue_redraw()


## Marca a linha e, se preciso, rola até ela aparecer.
func select(id: String) -> void:
	selected_id = id
	if size.y > ROW_H:
		for i in rows.size():
			if rows[i].id == id:
				scroll = clamp(scroll, (i + 1) * ROW_H - size.y, i * ROW_H)
	scroll = clamp(scroll, 0.0, max_scroll())
	queue_redraw()


func max_scroll() -> float:
	return max(rows.size() * ROW_H - size.y, 0.0)


func row_at(y: float) -> int:
	var i := int(floor((y + scroll) / ROW_H))
	return i if i >= 0 and i < rows.size() else -1


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and _finger < 0:
			_finger = event.index
			_start = event.position
			_start_scroll = scroll
			_dragging = false
			_velocity = 0.0
		elif not event.pressed and event.index == _finger:
			_finger = -1
			if not _dragging and not event.canceled:
				_tap(_start)
	elif event is InputEventScreenDrag and event.index == _finger:
		# arrastar rola a lista; só vira toque se o dedo quase não saiu do lugar
		if abs(event.position.y - _start.y) > 8.0:
			_dragging = true
		if _dragging:
			scroll = clamp(_start_scroll - (event.position.y - _start.y), 0.0, max_scroll())
			_velocity = -event.velocity.y
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_scroll_by(-ROW_H)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_scroll_by(ROW_H)
	elif event is InputEventPanGesture:
		_scroll_by(event.delta.y * 12.0)


func _scroll_by(d: float) -> void:
	scroll = clamp(scroll + d, 0.0, max_scroll())
	queue_redraw()


func _process(delta: float) -> void:
	# inércia depois de soltar o dedo
	if _finger >= 0 or abs(_velocity) < 20.0:
		return
	scroll = clamp(scroll + _velocity * delta, 0.0, max_scroll())
	_velocity *= pow(0.02, delta)
	if scroll <= 0.0 or scroll >= max_scroll():
		_velocity = 0.0
	queue_redraw()


func _tap(pos: Vector2) -> void:
	var i := row_at(pos.y)
	if i < 0:
		return
	var row: Dictionary = rows[i]
	if pos.x >= size.x - EYE_W:
		if row.get("can_hide", false):
			eye_pressed.emit(row.id)
			return
	elif pos.x >= size.x - EYE_W - LOCK_W and _shows_lock(row):
		lock_pressed.emit(row.id)
		return
	var now := Time.get_ticks_msec()
	if row.id == _last_tap_id and now - _last_tap_ms < 400:
		_last_tap_id = ""
		double_tapped.emit(row.id)
		return
	_last_tap_id = row.id
	_last_tap_ms = now
	picked.emit(row.id)


## O cadeado aparece nas linhas travadas e na linha selecionada (para poder travar).
func _shows_lock(row: Dictionary) -> bool:
	return row.get("can_lock", false) and (row.get("locked", false) or row.id == selected_id)


func _draw() -> void:
	var font := ThemeDB.fallback_font
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("#1b1e24")
	bg.set_corner_radius_all(8)
	draw_style_box(bg, Rect2(Vector2.ZERO, size))
	var first: int = max(int(floor(scroll / ROW_H)), 0)
	var last: int = min(int(ceil((scroll + size.y) / ROW_H)), rows.size())
	for i in range(first, last):
		var row: Dictionary = rows[i]
		var y := i * ROW_H - scroll
		var sel: bool = row.id == selected_id
		if sel:
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(ACCENT, 0.85)
			sb.set_corner_radius_all(6)
			draw_style_box(sb, Rect2(4, y + 2, size.x - 8, ROW_H - 4))
		else:
			draw_line(Vector2(10, y + ROW_H - 0.5), Vector2(size.x - 10, y + ROW_H - 0.5), Color(1, 1, 1, 0.06), 1.0)
		var hidden: bool = row.get("hidden", false)
		var fade := 0.4 if hidden else 1.0
		var icon: Texture2D = row.get("icon")
		if icon != null:
			draw_texture_rect(icon, Rect2(12, y + (ROW_H - 24.0) * 0.5, 24, 24), false, Color(1, 1, 1, fade))
		var lock := _shows_lock(row)
		var text_w := size.x - 46.0 - EYE_W - (LOCK_W if lock else 0.0)
		draw_string(font, Vector2(46, y + ROW_H * 0.5 + 6.5), String(row.get("title", "")), HORIZONTAL_ALIGNMENT_LEFT, text_w, 18,
			Color(Color.WHITE if sel else Color("#d7dbe0", 0.9), fade))
		if row.get("can_hide", false):
			var eye := Icons.tex("eye_off" if hidden else "eye", Color.WHITE if sel or hidden else Icons.DEFAULT_COLOR)
			draw_texture_rect(eye, Rect2(size.x - EYE_W + 10, y + (ROW_H - 22.0) * 0.5, 22, 22), false, Color(1, 1, 1, 1.0 if hidden or sel else 0.55))
		if lock:
			var locked: bool = row.get("locked", false)
			var tex := Icons.tex("lock" if locked else "unlock", Color.WHITE if sel else Icons.DEFAULT_COLOR)
			draw_texture_rect(tex, Rect2(size.x - EYE_W - LOCK_W + 9, y + (ROW_H - 22.0) * 0.5, 22, 22), false, Color(1, 1, 1, 1.0 if locked else 0.6))
	if max_scroll() > 0.0:
		var h: float = max(size.y * size.y / (rows.size() * ROW_H), 28.0)
		draw_rect(Rect2(size.x - 4, scroll / max_scroll() * (size.y - h), 3, h), Color(1, 1, 1, 0.25))
