class_name CaretBar
extends HBoxContainer
## Botões para andar com o cursor num campo de texto. No iPad as setas do teclado físico não
## chegam aos campos, então o cursor anda por aqui: um caractere por toque (segurar repete),
## ou direto até o começo e o fim do texto.

var target: TextEdit
var _step := 0
var _timer: Timer


func _init(label_text := "") -> void:
	add_theme_constant_override("separation", 8)
	var hint := Label.new()
	hint.text = label_text
	hint.add_theme_color_override("font_color", Color("#9aa5b1"))
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(hint)
	for step in [[-1000, "caret_l", true], [-1, "caret_l", false], [1, "caret_r", false], [1000, "caret_r", true]]:
		var b := Button.new()
		b.icon = Icons.tex(step[1])
		b.text = "|" if step[2] else ""
		b.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT if step[0] > 0 and step[2] else HORIZONTAL_ALIGNMENT_LEFT
		if not step[2]:
			b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.add_theme_constant_override("icon_max_width", 20)
		b.custom_minimum_size = Vector2(56, 44)
		b.focus_mode = Control.FOCUS_NONE   # o teclado continua aberto e o campo continua com o foco
		b.button_down.connect(hold.bind(step[0]))
		b.button_up.connect(release)
		add_child(b)
	_timer = Timer.new()
	_timer.timeout.connect(_tick)
	add_child(_timer)


## Passa a mexer neste campo sempre que ele estiver com o foco.
func watch(edit: TextEdit) -> void:
	if target == null:
		target = edit
	edit.focus_entered.connect(func(): target = edit)


## Anda com o cursor `step` caracteres (negativo volta). Passa de uma linha para a outra.
func move(step: int) -> void:
	if target == null or not is_instance_valid(target):
		return
	var line := target.get_caret_line()
	var col := target.get_caret_column()
	var n: int = abs(step)
	while n > 0:
		var length := target.get_line(line).length()
		if step < 0:
			if col > 0:
				var d: int = min(n, col)
				col -= d
				n -= d
			elif line > 0:
				line -= 1
				col = target.get_line(line).length()
				n -= 1
			else:
				break
		else:
			if col < length:
				var d: int = min(n, length - col)
				col += d
				n -= d
			elif line < target.get_line_count() - 1:
				line += 1
				col = 0
				n -= 1
			else:
				break
	target.deselect()
	target.set_caret_line(line)
	target.set_caret_column(col)
	if not target.has_focus() and target.is_inside_tree():
		target.grab_focus()


func hold(step: int) -> void:
	_step = step
	move(step)
	_timer.start(0.4)   # segurar repete


func release() -> void:
	_step = 0


func _tick() -> void:
	if _step == 0:
		_timer.stop()
		return
	move(_step)
	_timer.start(0.06)
