class_name SampleRaffi
## Projeto de exemplo: a abertura do Raffi no píer (Take 1 do storyboard).
## Píer com postes e cordas, cesto, mesa com o tabuleiro e os 2 caranguejos, o barco chegando com o
## Raffi, a ilha com o farol, o sol baixo e as nuvens. Uma câmera baixa anda pelo eixo do píer em 8 s
## e para perto da mesa; um caranguejo vira para o mar antes do outro.
## Tudo é bloqueio de posição e escala, montado com formas simples (não é a arte final).

const DECK := 0.9  # altura do tablado do píer


static func _p(shape: String, size: Array, pos: Array, color: String, rot := [0, 0, 0], glow := false) -> Dictionary:
	var d := {"shape": shape, "size": size, "pos": pos, "rot": rot, "color": color}
	if glow:
		d.glow = true
	return d


static func _obj(title: String, pos: Array, parts: Array, locked := false, rot := [0, 0, 0]) -> Dictionary:
	return Project.add_element({"kind": "object", "shape": "parts", "title": title, "color": "#9aa5b1", "locked": locked,
		"pos": pos, "rot": rot, "scale": [1, 1, 1], "props": {"parts": parts}})


static func _look(el: Dictionary, from: Vector3, to: Vector3) -> void:
	var t := Transform3D(Basis.looking_at(to - from, Vector3.UP), from)
	el.pos = Anim.arr(from)
	el.rot = Anim.arr(t.basis.get_euler() * 180.0 / PI)
	el.scale = [1, 1, 1]


static func _key(el: Dictionary, t: float, pos, rot) -> void:
	var k := {"t": t, "pos": pos if pos is Array else Anim.arr(pos), "rot": rot if rot is Array else Anim.arr(rot), "scale": [1, 1, 1]}
	if el.kind == "camera":
		k.lens = el.props.lens
	Anim.set_key(Project.keys_for(el.id, true), k)


static func build() -> void:
	Project.new_project("Raffi no píer")
	var take := Project.current_take()
	take.duration = 8.0
	take.sky = "#f0b27a"

	_obj("Mar", [0, 0, 0], [_p("box", [160, 0.1, 160], [0, -0.02, 0], "#2a6f97")], true)

	# píer: tablado, postes dos dois lados e cordas entre eles
	var pier := [_p("box", [3.0, 0.15, 16.0], [0, DECK - 0.075, 0], "#8d6e4a")]
	for z in [-8, -4, 0, 4, 8]:
		for x in [-1.5, 1.5]:
			pier.append(_p("cylinder", [0.24, 1.75, 0.24], [x, 0.875, z], "#5c4630"))
	for z in [-6, -2, 2, 6]:
		for x in [-1.5, 1.5]:
			pier.append(_p("cylinder", [0.05, 4.0, 0.05], [x, 1.5, z], "#d9c9a3", [90, 0, 0]))
	_obj("Píer", [0, 0, 0], pier, true)

	_obj("Cesto", [-1.0, DECK, 1.5], [
		_p("box", [0.7, 0.42, 0.5], [0, 0.21, 0], "#7a5c3a"),
		_p("cylinder", [0.3, 0.06, 0.3], [0, 0.44, 0], "#4a3826"),
	], false, [0, 20, 0])

	var wood := "#a47148"
	var table := [_p("box", [1.1, 0.06, 0.8], [0, 0.72, 0], wood)]
	for x in [-0.47, 0.47]:
		for z in [-0.32, 0.32]:
			table.append(_p("box", [0.07, 0.7, 0.07], [x, 0.35, z], "#7f5539"))
	_obj("Mesa", [0, DECK, -5], table)

	var board := [_p("box", [0.56, 0.02, 0.56], [0, 0.01, 0], "#3b2f2f"), _p("box", [0.5, 0.02, 0.5], [0, 0.025, 0], "#e9e2cf")]
	for i in 4:
		var x := -0.19 + i * 0.127
		board.append(_p("cylinder", [0.045, 0.09, 0.045], [-0.19, 0.08, x], "#f5f0e1"))
		board.append(_p("cylinder", [0.045, 0.09, 0.045], [0.19, 0.08, x], "#2b2b2b"))
	board.append(_p("cone", [0.06, 0.14, 0.06], [-0.06, 0.105, 0.06], "#f5f0e1"))
	board.append(_p("cone", [0.06, 0.14, 0.06], [0.06, 0.105, -0.06], "#2b2b2b"))
	_obj("Tabuleiro", [0, DECK + 0.75, -5], board)

	# caranguejos: frente para +Z; começam um de frente para o outro, com o tabuleiro no meio
	var crab_a := _obj("Caranguejo 1", [-0.95, DECK, -5], _crab("#d1495b"), false, [0, 90, 0])
	var crab_b := _obj("Caranguejo 2", [0.95, DECK, -5], _crab("#e76f51"), false, [0, -90, 0])
	_key(crab_a, 0.0, crab_a.pos, [0, 90, 0])
	_key(crab_a, 3.0, crab_a.pos, [0, 90, 0])
	_key(crab_a, 4.0, crab_a.pos, [0, 180, 0])
	_key(crab_b, 0.0, crab_b.pos, [0, -90, 0])
	_key(crab_b, 5.0, crab_b.pos, [0, -90, 0])
	_key(crab_b, 6.0, crab_b.pos, [0, -180, 0])

	# barco chegando, com o Raffi em pé nele
	var boat := _obj("Barco", [3.0, 0, -34], [
		_p("box", [1.4, 0.5, 3.0], [0, 0.25, 0], "#b5651d"),
		_p("box", [1.0, 0.46, 0.8], [0, 0.27, 1.8], "#a0561a"),
		_p("box", [1.2, 0.08, 0.3], [0, 0.5, -0.6], "#7f4f24"),
		_p("cylinder", [0.08, 2.6, 0.08], [0, 1.8, 0.5], "#5c4630"),
		_p("box", [0.04, 1.6, 1.2], [0, 2.1, -0.15], "#f4f1de"),
	])
	var raffi := Project.add_element({"kind": "character", "title": "Raffi", "color": "#e07a5f",
		"pos": [3.0, 0.5, -34.6], "rot": [0, 180, 0], "scale": [1, 1, 1]})
	_key(boat, 0.0, [3.0, 0, -34], [0, 0, 0])
	_key(boat, 8.0, [2.4, 0, -12], [0, 0, 0])
	_key(raffi, 0.0, [3.0, 0.5, -34.6], [0, 180, 0])
	_key(raffi, 8.0, [2.4, 0.5, -12.6], [0, 180, 0])

	_obj("Ilha com farol", [-17, 0, -52], [
		_p("sphere", [16, 3.2, 11], [0, 0.2, 0], "#6a994e"),
		_p("cylinder", [1.7, 7.0, 1.7], [1.5, 4.6, 0], "#f8f9fa"),
		_p("cylinder", [1.8, 1.3, 1.8], [1.5, 5.0, 0], "#c1121f"),
		_p("cylinder", [1.3, 1.0, 1.3], [1.5, 8.6, 0], "#ffd166", [0, 0, 0], true),
		_p("cone", [2.0, 1.3, 2.0], [1.5, 9.7, 0], "#c1121f"),
	], true)
	_obj("Sol", [10, 0, -95], [_p("sphere", [14, 14, 14], [0, 5.5, 0], "#ffb703", [0, 0, 0], true)], true)
	var clouds := []
	for c in [[-26, 17, -70, 1.0], [-2, 20, -84, 1.3], [26, 15, -66, 0.9]]:
		for b in [[0, 0, 0, 9, 2.6], [5, 0.6, 1, 6, 2.2], [-5, 0.3, -1, 6.5, 2.0]]:
			clouds.append(_p("sphere", [b[3] * c[3], b[4] * c[3], 4 * c[3]], [c[0] + b[0] * c[3], c[1] + b[1], c[2] + b[2]], "#fff4e6"))
	_obj("Nuvens", [0, 0, 0], clouds, true)

	var sun := Project.add_element({"kind": "light", "title": "Sol baixo", "color": "#ffcf99", "props": {"type": "sun", "energy": 1.5}})
	_look(sun, Vector3(8, 6, -26), Vector3(0, 1, -2))
	var fill := Project.add_element({"kind": "light", "title": "Luz do céu", "color": "#bcd4ff", "props": {"type": "sun", "energy": 0.55}})
	_look(fill, Vector3(-5, 8, 10), Vector3(0, 1, -5))

	# câmera baixa andando pelo eixo do píer até perto da mesa
	var cam := Project.add_element({"kind": "camera", "title": "Câmera A", "props": {"lens": 28.0}})
	var target := Vector3(0.3, 1.75, -6)
	_look(cam, Vector3(0.15, 1.4, 7.4), target)
	take.activeCameraId = cam.id
	_key(cam, 0.0, cam.pos, cam.rot)
	var end := cam.duplicate(true)
	_look(end, Vector3(0, 1.45, -2.4), target)
	_key(cam, 8.0, end.pos, end.rot)
	_notes(boat, raffi, crab_a, crab_b, cam)


## Anotações de exemplo para a IA: mostram onde se escreve e o que vai junto com o vídeo.
static func _notes(boat: Dictionary, raffi: Dictionary, crab_a: Dictionary, crab_b: Dictionary, cam: Dictionary) -> void:
	Project.data.direction = {
		"style": "Desenho animado 2D de traço limpo, luz de pôr do sol. As formas simples do previs marcam só posição, tamanho e movimento.",
		"never": "pessoas no píer\ncasas ou construções além do farol",
	}
	Project.data.cast = {
		boat.id: {"desc": "Barquinho de madeira com um mastro curto e uma vela pequena, para uma pessoa.", "never": "remos na água\nmotor"},
		raffi.id: {"desc": "Raffi: homem jovem de barba ruiva, camisa jeans, calça cáqui, aljava e um arco nas costas. Um caranguejo pequeno laranja no ombro esquerdo.",
			"never": "segundo arco\nrosto visível antes de chegar ao píer"},
	}
	var take := Project.current_take()
	Project.data.sequence = {"clips": [{"id": Project.uid(), "takeId": take.id, "in": 0.0, "out": float(take.duration),
		"note": "Abertura no píer ao pôr do sol. A câmera baixa avança pelo píer até a mesa enquanto o barco do Raffi se aproxima ao fundo."}], "audio": []}
	_note(crab_a, 4.0, "vira de repente para o mar: percebeu o barco chegando")
	_note(crab_b, 6.0, "só agora percebe e vira também, mais devagar")
	_note(cam, 8.0, "a câmera freia suave e para perto da mesa")


static func _note(el: Dictionary, t: float, text: String) -> void:
	var keys := Project.keys_for(el.id)
	var i := Anim.key_at(keys, t)
	if i >= 0:
		keys[i].note = text


static func _crab(color: String) -> Array:
	var parts := [_p("sphere", [0.62, 0.36, 0.46], [0, 0.58, 0], color)]
	for side in [-1, 1]:
		for i in 3:
			parts.append(_p("box", [0.34, 0.05, 0.05], [side * 0.36, 0.3, -0.14 + i * 0.14], color, [0, 0, side * -55]))
		parts.append(_p("box", [0.06, 0.06, 0.3], [side * 0.3, 0.62, 0.3], color))
		parts.append(_p("sphere", [0.2, 0.16, 0.24], [side * 0.3, 0.64, 0.5], "#9d2b3a"))
		parts.append(_p("cylinder", [0.03, 0.16, 0.03], [side * 0.11, 0.82, 0.14], color))
		parts.append(_p("sphere", [0.08, 0.08, 0.08], [side * 0.11, 0.92, 0.14], "#ffffff"))
		parts.append(_p("sphere", [0.04, 0.04, 0.04], [side * 0.11, 0.92, 0.175], "#111111"))
	return parts
