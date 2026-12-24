extends SceneTree
## Testes headless: godot --headless --path app -s res://tests/run_tests.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	if cond:
		print("  ok   ", label)
	else:
		failures += 1
		printerr("  FALHA ", label)


func _initialize() -> void:
	print("Cenaria — testes")
	var state = load("res://scripts/core/project_state.gd").new()
	state.new_project("Teste")

	# duplicar take mantém ids dos elementos e cria take novo
	var el = state.add_element({"title": "Ana", "kind": "character", "transform": [0, 0, 0]})
	var first = state.current_take()
	var copy = state.duplicate_take(first.id)
	check(copy.number == 2, "take duplicado recebe número 2")
	check(copy.sourceTakeId == first.id, "take duplicado aponta para o de origem")
	check(copy.elements[0].id == el.id, "elementos mantêm id entre takes")
	copy.elements[0].title = "Ana (alterada)"
	check(first.elements[0].title == "Ana", "alterar o take novo não muda o original")

	# cena nova continua de onde a outra parou, sem keyframes
	state.select_take(first.id)
	var mover = state.add_element({"title": "Barco", "kind": "object", "pos": [0, 0, 0], "rot": [0, 0, 0], "scale": [1, 1, 1]})
	Anim.set_key(state.keys_for(mover.id, true), {"t": 0.0, "pos": [0, 0, 0], "rot": [0, 0, 0], "scale": [1, 1, 1]})
	Anim.set_key(state.keys_for(mover.id, true), {"t": 4.0, "pos": [8, 0, 0], "rot": [0, 0, 0], "scale": [1, 1, 1]})
	var next = state.new_take(first.id, 4.0)
	var moved = next.elements.filter(func(e): return e.id == mover.id)
	check(moved.size() == 1 and abs(moved[0].pos[0] - 8.0) < 0.01, "cena nova começa onde a anterior terminou")
	check(next.tracks.is_empty() and first.tracks.size() == 1, "cena nova nasce sem keyframes e não mexe na original")
	state.remove_take(next.id)
	check(state.find_take(next.id).is_empty(), "remover take")

	# resposta da IA é validada na entrada
	var ok = AiPanel.parse_model('Claro! ```json\n{"name": "Banco", "parts": [{"shape": "box", "size": [1.5, 0.1, 0.4], "pos": [0, 0.45, 0], "color": "#8d6e4a"}, {"shape": "foguete", "size": [1, 1, 1], "pos": [0, 0, 0]}, {"shape": "sphere", "size": [1, "x", 1], "pos": [0, 0, 0]}, {"shape": "cylinder", "size": 0.3, "pos": [0, 9999, 0]}]}\n```')
	check(ok.error == "" and ok.name == "Banco" and ok.parts.size() == 2, "IA: aceita só as partes válidas")
	check(ok.parts[1].pos[1] == 500.0 and ok.parts[1].size == [0.3, 0.3, 0.3], "IA: números fora do limite são contidos")
	check(AiPanel.parse_model("não sei fazer isso").error != "", "IA: resposta sem JSON vira erro")
	check(AiPanel.parse_model('{"parts": []}').error != "", "IA: objeto sem partes vira erro")

	# histórico de desfazer/refazer
	var h := History.new()
	var hdoc := {"id": "p1", "name": "Filme", "sequence": {"clips": [{"id": "c1", "takeId": "t1", "in": 0.0, "out": 4.0}]},
		"scenes": [{"takes": [{"id": "t1", "activeCameraId": "", "elements": [{"id": "e1", "title": "Barco", "pos": [0, 0, 0]}], "tracks": []}]}]}
	h.reset(hdoc, {"clip": "c1", "time": 0.0})
	check(not h.can_undo() and not h.can_redo(), "histórico começa sem nada para desfazer")
	check(not h.commit(hdoc), "estado igual não cria passo")
	hdoc.scenes[0].takes[0].elements[0].pos = [3, 0, 0]
	check(h.commit(hdoc, {"clip": "c1", "time": 2.0}) and h.can_undo(), "mudança cria um passo")
	check(h.steps[1].label == ["HIST_EDIT", "Barco"], "rótulo: alterar elemento")
	hdoc.scenes[0].takes[0].tracks.append({"elementId": "e1", "keys": [{"t": 0.0, "pos": [0, 0, 0]}]})
	h.commit(hdoc)
	check(h.steps[2].label == ["HIST_ANIM", "Barco"], "rótulo: keyframe do elemento")
	hdoc.sequence.clips[0].out = 6.0
	h.commit(hdoc)
	check(h.steps[3].label == ["HIST_SCENE_TRIM", ""], "rótulo: duração da cena")
	hdoc.sequence.clips.append({"id": "c2", "takeId": "t1", "in": 3.0, "out": 6.0})
	h.commit(hdoc)
	check(h.steps[4].label == ["HIST_SCENE_CUT", ""], "rótulo: cortar cena (cena a mais, mesmo take)")
	var hback := h.undo()
	check(hback.label == ["HIST_SCENE_CUT", ""] and hback.data.sequence.clips.size() == 1, "desfazer devolve o estado anterior e diz o que desfez")
	hback.data.sequence.clips[0].out = 99.0
	check(h.steps[3].data.sequence.clips[0].out == 6.0, "o estado devolvido é uma cópia: mexer nele não estraga o histórico")
	check(h.redo().data.sequence.clips.size() == 2 and not h.can_redo(), "refazer volta ao estado seguinte")
	h.undo()
	h.undo()
	hdoc = h.undo().data
	check(hdoc.scenes[0].takes[0].elements[0].pos == [3, 0, 0] and hdoc.scenes[0].takes[0].tracks.is_empty(), "três desfazer voltam três passos")
	hdoc.scenes[0].takes[0].elements.append({"id": "e2", "title": "Farol", "pos": [1, 0, 0]})
	check(h.commit(hdoc) and not h.can_redo() and h.steps.size() == 3, "mudança nova descarta o que havia para refazer")
	check(h.steps[2].label == ["HIST_ADD", "Farol"], "rótulo: adicionar elemento")
	check(h.go_to(0).data.scenes[0].takes[0].elements[0].pos == [0, 0, 0] and h.index == 0, "histórico: pular para um passo")
	check(History.describe(hdoc, {"id": "p2", "name": "Outro"}) == ["HIST_PROJECT", "Outro"], "rótulo: troca de projeto")
	for i in History.MAX_STEPS + 5:
		hdoc.name = "Filme %d" % i
		h.commit(hdoc)
	check(h.steps.size() == History.MAX_STEPS and h.index == History.MAX_STEPS - 1, "histórico tem tamanho máximo")

	# lista de elementos: linha sob o dedo e rolagem
	var el_list := ElementList.new()
	el_list.size = Vector2(240, 100)
	el_list.set_rows([{"id": "a", "title": "A"}, {"id": "b", "title": "B"}, {"id": "c", "title": "C"}, {"id": "d", "title": "D"}], "")
	check(el_list.row_at(10) == 0 and el_list.row_at(ElementList.ROW_H + 5) == 1 and el_list.row_at(999) == -1, "lista: linha sob o dedo")
	check(is_equal_approx(el_list.max_scroll(), 4 * ElementList.ROW_H - 100), "lista: quanto dá para rolar")
	el_list.select("d")
	check(el_list.scroll > 0.0 and el_list.row_at(95) == 3, "lista: selecionar rola até a linha aparecer")
	el_list.free()

	# JSON ida e volta
	var text: String = state.to_json()
	var other = load("res://scripts/core/project_state.gd").new()
	check(other.load_json(text) == "", "projeto carrega do JSON")
	check(other.data.scenes[0].takes.size() == 2, "JSON preserva os takes")
	check(other.load_json("{\"schemaVersion\": 99, \"scenes\": [{}]}") != "", "rejeita schema desconhecido")

	# formatos de saída
	check(Recorder.output_size("16:9", 1080) == Vector2i(1920, 1080), "16:9 1080p = 1920x1080")
	check(Recorder.output_size("9:16", 1080) == Vector2i(1080, 1920), "9:16 = 1080x1920")
	check(Recorder.output_size("2.39:1", 1080) == Vector2i(1920, 802), "2.39:1 = 1920x802 (altura par)")
	check(Recorder.output_size("4:3", 1080) == Vector2i(1440, 1080), "4:3 = 1440x1080")

	# glTF: exporta uma cena gerada e importa de volta pelo carregador genérico
	var scene := Node3D.new()
	scene.name = "Kit"
	var chair := MeshInstance3D.new()
	chair.name = "Cadeira vermelha"
	chair.mesh = BoxMesh.new()
	scene.add_child(chair)
	var lamp := MeshInstance3D.new()
	lamp.name = "Luminaria"
	lamp.mesh = SphereMesh.new()
	scene.add_child(lamp)
	var doc := GLTFDocument.new()
	var gstate := GLTFState.new()
	doc.append_from_scene(scene, gstate)
	var path := "user://kit_teste.glb"
	check(doc.write_to_filesystem(gstate, path) == OK, "gera .glb de teste")
	var loaded := GltfLoader.load_file(ProjectSettings.globalize_path(path))
	check(loaded.error == "", "importa .glb em tempo de execução")
	check("Cadeira vermelha" in loaded.titles and "Luminaria" in loaded.titles, "títulos vêm dos nomes do Blender: %s" % [loaded.titles])
	if loaded.root:
		loaded.root.free()
	scene.free()

	# keyframes
	var el2 := {"pos": [0, 0, 0], "rot": [0, 0, 0], "scale": [1, 1, 1], "props": {"lens": 35.0}}
	var keys: Array = []
	Anim.set_key(keys, {"t": 2.0, "pos": [2, 0, 0], "rot": [0, 90, 0], "lens": 50.0})
	Anim.set_key(keys, {"t": 0.0, "pos": [0, 0, 0], "rot": [0, 0, 0], "lens": 24.0})
	check(keys[0].t == 0.0 and keys.size() == 2, "chaves ficam em ordem de tempo")
	Anim.set_key(keys, {"t": 2.005, "pos": [4, 0, 0], "rot": [0, 90, 0], "lens": 50.0})
	check(keys.size() == 2 and keys[1].pos[0] == 4, "chave no mesmo tempo é substituída")
	var mid := Anim.sample(el2, keys, 1.0)
	check(abs(mid.pos.x - 2.0) < 0.01, "posição no meio do caminho")
	check(abs(mid.rot.y - 45.0) < 0.5, "rotação interpolada (45°)")
	check(abs(mid.lens - 37.0) < 0.1, "lente interpolada")
	check(Anim.sample(el2, keys, 9.0).pos.x == 4.0, "depois da última chave fica parado")
	check(Anim.sample(el2, [], 1.0).lens == 35.0, "sem chaves usa os valores do elemento")
	check(Anim.remove_key(keys, 0.0) and keys.size() == 1, "apaga chave pelo tempo")

	# câmera de órbita: ida e volta da transformação
	var oc := OrbitCam.new()
	var xf := oc.xform()
	var oc2 := OrbitCam.new()
	oc2.from_xform(xf, oc.distance)
	check(oc2.xform().origin.distance_to(xf.origin) < 0.001 and oc2.pivot.distance_to(oc.pivot) < 0.001, "órbita reconstrói a vista")
	var before := oc.xform().origin
	oc.look(40, 10)
	check(oc.xform().origin.distance_to(before) < 0.001, "olhar em volta não move a câmera")

	# caminho de câmera
	var rig := CameraRig.new()
	root.add_child(rig)
	rig.set_points(PackedVector3Array([Vector3(0, 1, 5), Vector3(3, 1, 3), Vector3(5, 1, 0)]))
	rig.duration = 4.0
	rig.sample(0.0)
	var p0: Vector3 = rig.camera.position
	rig.sample(4.0)
	var p1: Vector3 = rig.camera.position
	check(p0.distance_to(Vector3(0, 1, 5)) < 0.05, "câmera começa no 1º ponto")
	check(p1.distance_to(Vector3(5, 1, 0)) < 0.05, "câmera termina no último ponto")
	rig.focal_length_mm = 50.0
	rig.apply_lens()
	check(abs(rig.camera.fov - 27.95) < 0.2, "lente 50 mm em Super 35 ≈ 28° horizontal")

	print("%d falha(s)" % failures)
	quit(1 if failures > 0 else 0)
