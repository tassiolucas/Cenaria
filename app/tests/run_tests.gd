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

	# cena mais curta ou mais longa: os tempos dos keyframes acompanham
	check(is_equal_approx(Anim.retime(1.0, 2.0, 8.0, 5.0), 1.0), "retime: antes da cena nada muda")
	check(is_equal_approx(Anim.retime(5.0, 2.0, 8.0, 5.0), 3.5), "retime: dentro da cena comprime na proporção")
	check(is_equal_approx(Anim.retime(8.0, 2.0, 8.0, 5.0), 5.0), "retime: o fim da cena vai para o novo fim")
	check(is_equal_approx(Anim.retime(9.5, 2.0, 8.0, 5.0), 6.5), "retime: depois da cena só desloca")
	check(is_equal_approx(Anim.retime(4.0, 0.0, 8.0, 16.0), 8.0), "retime: esticar dobra o tempo")

	# zoom em direção a um ponto
	var oz := OrbitCam.new()
	oz.distance = 30.0
	var target := Vector3(6, 0, -4)
	var eye0 := oz.xform().origin
	oz.zoom_at(0.5, target)
	var eye1 := oz.xform().origin
	check(is_equal_approx(oz.distance, 15.0) and (eye1 - target).is_equal_approx((eye0 - target) * 0.5), "zoom_at: a vista anda em linha reta até o ponto")
	oz.distance = OrbitCam.MIN_DISTANCE
	var eye2 := oz.xform().origin
	oz.zoom_at(0.5, target)
	check(oz.xform().origin.distance_to(target) < eye2.distance_to(target) - 0.5, "zoom_at: colado no pivô, aproximar continua andando")
	oz.zoom(100000.0)
	check(is_equal_approx(oz.distance, OrbitCam.MAX_DISTANCE) and OrbitCam.MAX_DISTANCE >= 400.0, "zoom: afasta até 400 m")

	# arquivo de projeto .cenaria
	var pj = load("res://scripts/core/project_state.gd").new()
	var tmp := "user://teste_arquivo"
	DirAccess.make_dir_recursive_absolute(tmp)
	DirAccess.make_dir_recursive_absolute(ProjectFile.ASSET_DIR)
	var asset := ProjectFile.ASSET_DIR + "/teste_modelo.glb"
	var af := FileAccess.open(asset, FileAccess.WRITE)
	af.store_buffer(PackedByteArray([1, 2, 3, 4, 5]))
	af.close()
	pj.new_project("Píer: teste/1")
	pj.add_element({"kind": "object", "shape": "glb", "title": "Modelo", "props": {"path": asset, "node": "x"}})
	check(ProjectFile.asset_paths(pj.data) == [asset], "arquivo: acha os modelos que o projeto usa")
	check(ProjectFile.safe_name("Píer: teste/1") == "Píer- teste-1" and ProjectFile.safe_name("  ") == "Projeto", "arquivo: nome de arquivo seguro")
	var pf := tmp + "/a.cenaria"
	check(ProjectFile.pack(pj.data, pf) == "" and FileAccess.file_exists(pf), "arquivo: grava o .cenaria")
	var saved_json: String = pj.to_json()
	DirAccess.remove_absolute(asset)
	var un := ProjectFile.unpack(pf)
	check(un.error == "" and JSON.parse_string(un.json) == JSON.parse_string(saved_json), "arquivo: o projeto volta igual")
	check(FileAccess.get_file_as_bytes(asset) == PackedByteArray([1, 2, 3, 4, 5]), "arquivo: o modelo importado volta junto")
	pj.new_project("Outro")
	check(pj.load_json(un.json) == "" and pj.data.name == "Píer: teste/1", "arquivo: o projeto lido abre")
	# entrada hostil: caminho para fora da pasta e tipo de arquivo que não é modelo
	var zp := ZIPPacker.new()
	zp.open(tmp + "/ruim.cenaria")
	zp.start_file("project.json")
	zp.write_file(saved_json.to_utf8_buffer())
	zp.close_file()
	for name in ["assets/../fora.glb", "assets/sub/dentro.glb", "assets/script.gd", "fora2.glb"]:
		zp.start_file(name)
		zp.write_file(PackedByteArray([9]))
		zp.close_file()
	zp.close()
	check(ProjectFile.unpack(tmp + "/ruim.cenaria").error == "", "arquivo: lê o projeto mesmo com entradas estranhas")
	check(not FileAccess.file_exists("user://fora.glb") and not FileAccess.file_exists(ProjectFile.ASSET_DIR + "/dentro.glb")
		and not FileAccess.file_exists(ProjectFile.ASSET_DIR + "/script.gd") and not FileAccess.file_exists(ProjectFile.ASSET_DIR + "/fora.glb")
		and not FileAccess.file_exists(ProjectFile.ASSET_DIR + "/fora2.glb"), "arquivo: ignora caminhos para fora e tipos que não são modelo")
	var junk := FileAccess.open(tmp + "/lixo.cenaria", FileAccess.WRITE)
	junk.store_string("nada")
	junk.close()
	check(ProjectFile.unpack(tmp + "/lixo.cenaria").error != "", "arquivo: recusa o que não é projeto")
	check(pj.load_json('{"schemaVersion": %d, "scenes": [{"id": "a", "takes": []}]}' % pj.SCHEMA_VERSION) != "" and pj.data.name == "Píer: teste/1", "arquivo: projeto com cena vazia é recusado e o aberto não muda")
	# cópia automática do arquivo de trabalho
	DirAccess.make_dir_recursive_absolute(ProjectFile.BACKUP_DIR)
	for old in DirAccess.get_files_at(ProjectFile.BACKUP_DIR):
		DirAccess.remove_absolute(ProjectFile.BACKUP_DIR + "/" + old)
	var work := tmp + "/atual.json"
	var wf := FileAccess.open(work, FileAccess.WRITE)
	wf.store_string("{ projeto pela metade")
	wf.close()
	var b1 := ProjectFile.backup(work)
	check(b1 != "" and FileAccess.get_file_as_string(b1) == "{ projeto pela metade", "cópia automática: guarda o arquivo como está, mesmo ilegível")
	check(ProjectFile.backup(work) == b1 and DirAccess.get_files_at(ProjectFile.BACKUP_DIR).size() == 1, "cópia automática: não repete se nada mudou")
	check(FileAccess.get_file_as_string(work) == "{ projeto pela metade", "cópia automática: não toca no arquivo de trabalho")
	check(ProjectFile.backup(tmp + "/nao_existe.json") == "", "cópia automática: sem arquivo, não faz nada")
	wf = FileAccess.open(work, FileAccess.WRITE)
	wf.store_string("{ outra versão")
	wf.close()
	var b2 := ProjectFile.backup(work)
	check(b2 != b1 and FileAccess.get_file_as_string(b1) == "{ projeto pela metade" and FileAccess.get_file_as_string(b2) == "{ outra versão", "cópia automática: no mesmo minuto, a nova não apaga a anterior")
	DirAccess.remove_absolute(b2)
	for f in ["a.cenaria", "ruim.cenaria", "lixo.cenaria", "atual.json"]:
		DirAccess.remove_absolute(tmp + "/" + f)
	DirAccess.remove_absolute(b1)
	DirAccess.remove_absolute(asset)

	print("%d falha(s)" % failures)
	quit(1 if failures > 0 else 0)
