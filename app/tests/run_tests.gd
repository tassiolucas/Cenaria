extends SceneTree
## Testes headless: godot --headless --path app -s res://tests/run_tests.gd

var failures := 0


class FakeVault extends Object:
	var data := {}
	var broken := false
	func secret_set(n: String, v: String) -> String:
		if broken:
			return "erro"
		data[n] = v
		return ""
	func secret_get(n: String) -> String:
		return data.get(n, "")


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
	# levar para outro aparelho: exportar é uma cópia byte a byte; importar vai para a pasta Projetos
	var away := tmp + "/exportado.cenaria"
	check(ProjectFile.copy_file(pf, away) and FileAccess.get_file_as_bytes(away) == FileAccess.get_file_as_bytes(pf), "importar: exportar copia o arquivo inteiro")
	var im1 := ProjectFile.import_file(away)
	var im2 := ProjectFile.import_file(away)
	check(im1.error == "" and im2.error == "" and im1.path != im2.path and im1.path.begins_with(ProjectFile.DIR + "/"), "importar: vai para a pasta Projetos sem gravar por cima")
	var count := DirAccess.get_files_at(ProjectFile.DIR).size()
	check(ProjectFile.import_file(tmp + "/lixo.cenaria").error != "" and ProjectFile.import_file(tmp + "/nao_existe").error != ""
		and DirAccess.get_files_at(ProjectFile.DIR).size() == count, "importar: recusa o que não é projeto e não deixa sobra")
	for p in [away, im1.path, im2.path]:
		DirAccess.remove_absolute(p)
	for f in ["a.cenaria", "ruim.cenaria", "lixo.cenaria", "atual.json"]:
		DirAccess.remove_absolute(tmp + "/" + f)
	DirAccess.remove_absolute(b1)
	DirAccess.remove_absolute(asset)

	# ------------------------------------------------ anotações e roteiro de direção
	# o comentário continua na chave quando ela é regravada (mexer no objeto não apaga o texto)
	var nk := [{"t": 1.0, "pos": [0, 0, 0], "note": "salta"}]
	Anim.set_key(nk, {"t": 1.0, "pos": [1, 0, 0]})
	check(nk.size() == 1 and nk[0].note == "salta" and nk[0].pos == [1, 0, 0], "comentário continua na chave regravada")
	Anim.set_key(nk, {"t": 1.0, "pos": [1, 0, 0], "note": ""})
	check(nk[0].note == "", "comentário apagado de propósito fica apagado")

	# enquadramento: onde uma caixa aparece no quadro
	var fcam := Transform3D(Basis(), Vector3(0, 1, 0))   # olhando para -Z
	var ffov := Framing.fov_for_lens(28.0)
	check(is_equal_approx(ffov, SceneWorld.fov_for_lens(28.0)), "enquadramento usa a mesma lente das câmeras da cena")
	var cube := AABB(Vector3(-0.5, -0.5, -0.5), Vector3.ONE)
	var half: float = 10.0 * tan(deg_to_rad(ffov) * 0.5)   # meia largura do quadro a 10 m
	var fp := Framing.project(fcam, ffov, 16.0 / 9.0, Framing.corners(Framing.xform(Vector3(0, 1, -10), Vector3.ZERO), cube))
	var wexp: float = 1.0 / (2.0 * 9.5 * tan(deg_to_rad(ffov) * 0.5))
	check(fp.visible and fp.box.get_center().distance_to(Vector2(0.5, 0.5)) < 0.001, "cubo à frente aparece no centro do quadro")
	check(abs(fp.box.size.x - wexp) < 0.002 and abs(fp.box.size.y - wexp * 16.0 / 9.0) < 0.004 and is_equal_approx(fp.inside, 1.0) and fp.cut.is_empty(),
		"cubo de 1 m a 10 m ocupa a largura e a altura esperadas (%.3f x %.3f)" % [fp.box.size.x, fp.box.size.y])
	check(abs(fp.distance - 10.0) < 0.001, "distância até a câmera")
	fp = Framing.project(fcam, ffov, 16.0 / 9.0, Framing.corners(Framing.xform(Vector3(0, 1, 10), Vector3.ZERO), cube))
	check(not fp.visible, "o que está atrás da câmera não está em quadro")
	fp = Framing.project(fcam, ffov, 16.0 / 9.0, Framing.corners(Framing.xform(Vector3(-half, 1, -10), Vector3.ZERO), cube))
	check(fp.visible and fp.cut == ["left"] and fp.inside > 0.3 and fp.inside < 0.7, "cubo na borda esquerda aparece cortado pela esquerda (%.2f dentro)" % fp.inside)
	fp = Framing.project(fcam, ffov, 16.0 / 9.0, Framing.corners(Framing.xform(Vector3(half * 2.0, 1, -10), Vector3.ZERO), cube))
	check(not fp.visible, "cubo além da borda direita está fora de quadro")
	check(Framing.thirds(Vector2(0.1, 0.9)) == ["left", "bottom"] and Framing.thirds(Vector2(0.5, 0.5)) == ["center", "middle"], "terços da tela")
	check(Framing.nearest_edge(Vector2(0.05, 0.5)) == "left" and Framing.nearest_edge(Vector2(0.6, 0.97)) == "bottom", "borda por onde sai de quadro")
	check(Framing.shot(0.3) == "wide" and Framing.shot(0.8) == "full" and Framing.shot(2.0) == "medium" and Framing.shot(3.0) == "closeup", "plano do personagem pela altura no quadro")
	var fch := Framing.xform(Vector3(0, 0, -5), Vector3(0, 180, 0))
	check(Framing.facing(Transform3D(), fch) == "front" and Framing.facing(Transform3D(), Framing.xform(Vector3(0, 0, -5), Vector3.ZERO)) == "back"
		and Framing.facing(Transform3D(), Framing.xform(Vector3(0, 0, -5), Vector3(0, 90, 0))) == "left", "personagem de frente, de costas e de perfil")

	# roteiro de direção de um filme de teste: câmera avança 8 m em 8 s, a ilha sai pela esquerda, o peixe salta
	TranslationServer.set_locale("pt")
	check(String(TranslationServer.translate("DIR_TITLE")) != "DIR_TITLE", "textos do roteiro carregados")
	var d_take := {"id": "t1", "activeCameraId": "cam", "duration": 8.0, "elements": [
		{"id": "cam", "kind": "camera", "title": "Câmera A", "pos": [0, 1.5, 10], "rot": [0, 0, 0], "props": {"lens": 28.0}},
		{"id": "boat", "kind": "object", "title": "Barco", "pos": [0, 0, -10], "rot": [0, 0, 0], "scale": [1, 1, 1]},
		{"id": "isle", "kind": "object", "title": "Ilha", "pos": [-6, 0, 0], "rot": [0, 0, 0], "scale": [1, 1, 1]},
		{"id": "hero", "kind": "character", "title": "Raffi", "pos": [0, 0, -9], "rot": [0, 0, 0], "scale": [1, 1, 1]},
		{"id": "fish", "kind": "object", "title": "Peixe", "pos": [3, -1, -12], "rot": [0, 0, 0], "scale": [1, 1, 1]},
		{"id": "lamp", "kind": "light", "title": "Sol", "pos": [0, 9, 0], "rot": [0, 0, 0]},
	], "tracks": [
		{"elementId": "cam", "keys": [{"t": 0.0, "pos": [0, 1.5, 10], "rot": [0, 0, 0], "scale": [1, 1, 1], "lens": 28.0},
			{"t": 8.0, "pos": [0, 1.5, 2], "rot": [0, 0, 0], "scale": [1, 1, 1], "lens": 28.0, "note": "freia perto do barco"}]},
		{"elementId": "fish", "keys": [{"t": 6.0, "pos": [3, -1, -12], "rot": [0, 0, 0], "scale": [1, 1, 1]},
			{"t": 6.5, "pos": [3, 1, -12], "rot": [0, 0, 0], "scale": [1, 1, 1], "note": "salta arqueando o corpo"},
			{"t": 7.0, "pos": [3, -1, -12], "rot": [0, 0, 0], "scale": [1, 1, 1]}]},
	]}
	var d_project := {"name": "Filme de teste", "direction": {"style": "Desenho 2D", "never": "pessoas no píer; casas"},
		"cast": {"boat": {"desc": "Bote de madeira", "never": "remos na água\nvela"}}}
	var d_scenes := [{"clip": {"id": "c1", "takeId": "t1", "in": 0.0, "out": 8.0, "note": "A câmera avança pelo píer"}, "take": d_take, "start": 0.0, "boxes": {
		"boat": AABB(Vector3(-0.7, 0, -1.5), Vector3(1.4, 0.5, 3)), "isle": AABB(Vector3(-2, 0, -2), Vector3(4, 3, 4)),
		"hero": AABB(Vector3(-0.22, 0, -0.22), Vector3(0.44, 1.74, 0.44)), "fish": AABB(Vector3(-0.3, -0.1, -0.1), Vector3(0.6, 0.2, 0.2))}}]
	var rdoc := Direction.build(d_project, d_scenes, {"file": "filme.mp4", "fps": 30, "frames": 240, "width": 1920, "height": 1080, "aspect": "16:9"})
	var ds: Dictionary = rdoc.scenes[0]
	check(rdoc.video.frames == 240 and ds.frames == [0, 239] and is_equal_approx(rdoc.video.duration, 8.0), "roteiro: duração e quadros do vídeo")
	var d_boat: Dictionary = rdoc.cast.filter(func(c): return c.title == "Barco")[0]
	check(d_boat.desc == "Bote de madeira" and d_boat.never == ["remos na água", "vela"] and not d_boat.animated, "roteiro: ficha do barco com descrição e nunca mostrar")
	check(rdoc.cast.size() == 4 and rdoc.cast.filter(func(c): return c.title == "Peixe")[0].animated, "roteiro: elenco tem só o que aparece (sem câmera nem luz)")
	check(rdoc.never_all == ["pessoas no píer", "casas", "remos na água", "vela"], "roteiro: lista negativa junta o filme e os elementos")
	check(rdoc.project.style == "Desenho 2D" and ds.note == "A câmera avança pelo píer", "roteiro: regras do filme e descrição da cena")
	var d_cm: Dictionary = ds.camera.moves[0]
	check(ds.camera.moves.size() == 1 and d_cm.types == ["dolly_in"] and is_equal_approx(d_cm.forward_m, 8.0), "roteiro: a câmera avança 8 m")
	check(Direction.camera_move_text(d_cm) == "avança 8.0 m", "roteiro: movimento da câmera em palavras (%s)" % Direction.camera_move_text(d_cm))
	var d_isle: Dictionary = ds.elements.filter(func(e): return e.title == "Ilha")[0]
	check(not d_isle.always and not d_isle.never_in_frame and d_isle.in_frame[0][0] == 0.0 and d_isle.exits.size() == 1 and d_isle.exits[0].side == "left"
		and d_isle.exits[0].t > 1.5 and d_isle.exits[0].t < 5.0, "roteiro: a ilha sai de quadro pela esquerda em %s s" % str(d_isle.exits[0].t if not d_isle.exits.is_empty() else -1))
	var d_fish: Dictionary = ds.elements.filter(func(e): return e.title == "Peixe")[0]
	check(d_fish.moves.size() == 2 and is_equal_approx(d_fish.moves[0].up_m, 2.0) and is_equal_approx(d_fish.moves[0].from, 6.0) and is_equal_approx(d_fish.moves[1].up_m, -2.0),
		"roteiro: o peixe sobe 2 m e desce 2 m entre os keyframes")
	check(ds.events.size() == 2 and ds.events[0].who == "Peixe" and ds.events[0].note == "salta arqueando o corpo" and is_equal_approx(ds.events[0].t, 6.5) and ds.events[0].frame == 195
		and ds.events[1].who == "Câmera A" and ds.events[1].frame == 239, "roteiro: comentários com tempo e quadro exatos")
	check(ds.events[0].framing.visible and ds.events[0].framing.center[0] > 0.5, "roteiro: o comentário traz o enquadramento do peixe (à direita)")
	check(ds.beats.size() == 2 and is_equal_approx(ds.beats[1].from, 6.5) and ds.beats[1].notes.size() == 2, "roteiro: trechos entre um comentário e o próximo")
	var d_hero: Dictionary = ds.samples[0].items.filter(func(i): return i.el == "Raffi")[0]
	check(d_hero.facing == "back" and d_hero.shot == "wide" and abs(d_hero.distance_m - 19.05) < 0.2, "roteiro: o personagem está de costas, em plano geral, a 19 m")
	check(ds.samples.size() == 17 and is_equal_approx(ds.samples[1].t, 0.5) and ds.samples[-1].frame == 239, "roteiro: amostras a cada meio segundo")
	var d_track: Array = rdoc.camera_track.frames
	check(d_track.size() == 240 and is_equal_approx(d_track[0][2], 10.0) and d_track[239][2] > 2.0 and d_track[239][2] < 2.05 and d_track[120][2] < d_track[60][2] and is_equal_approx(d_track[0][6], 1.0), "roteiro: câmera em cada quadro do vídeo")
	var re := Direction.camera_re10k(rdoc).strip_edges().split("\n")
	var re0 := re[1].split(" ")
	check(re.size() == 241 and re0.size() == 19 and re0[0] == "0" and abs(float(re0[1]) - 0.5 / tan(deg_to_rad(ffov) * 0.5)) < 0.0001
		and abs(float(re0[14]) - 1.5) < 0.0001 and abs(float(re0[18]) - 10.0) < 0.0001 and abs(float(re0[17]) + 1.0) < 0.0001,
		"roteiro: trilha da câmera no formato RealEstate10K")
	var md := Direction.markdown(rdoc)
	if OS.get_environment("CENARIA_MOSTRAR_ROTEIRO") != "":
		print(md)
	for needle in ["# Roteiro de direção: Filme de teste", "**Barco** (objeto, parado): Bote de madeira", "remos na água; vela", "salta arqueando o corpo",
			"**0:06.5** (quadro 195) **Peixe:**", "Ilha sai de quadro pela esquerda", "avança 8.0 m", "de costas para a câmera", "## Lista negativa", "A câmera avança pelo píer"]:
		check(md.contains(needle), "roteiro em texto traz: " + needle)
	check(not md.contains("DIR_") and not md.contains("STILL_"), "roteiro em texto sem chave de tradução solta")
	check(JSON.parse_string(JSON.stringify(rdoc)) != null, "roteiro vira JSON")
	# cena cortada: a segunda cena começa em 3 s do take e os tempos do filme seguem a ordem das cenas
	var d_two := [{"clip": {"id": "a", "takeId": "t1", "in": 6.0, "out": 8.0}, "take": d_take, "start": 0.0, "boxes": d_scenes[0].boxes},
		{"clip": {"id": "b", "takeId": "t1", "in": 0.0, "out": 3.0}, "take": d_take, "start": 2.0, "boxes": d_scenes[0].boxes}]
	var rdoc2 := Direction.build(d_project, d_two, {"file": "filme.mp4", "fps": 30, "frames": 150, "width": 1920, "height": 1080, "aspect": "16:9"})
	check(rdoc2.scenes[0].events[0].who == "Peixe" and is_equal_approx(rdoc2.scenes[0].events[0].t, 0.5) and rdoc2.scenes[1].frames == [60, 149] and rdoc2.scenes[1].events.is_empty(),
		"roteiro: em cena cortada o comentário cai no tempo do filme, não no do take")
	check(is_equal_approx(rdoc2.camera_track.frames[60][2], 10.0) and abs(rdoc2.camera_track.frames[0][2] - Anim.sample(d_take.elements[0], d_take.tracks[0]["keys"], 6.0).pos.z) < 0.001, "roteiro: a câmera troca de cena no quadro certo")
	# histórico: nomes das mudanças de texto
	var h_a := {"id": "p", "sequence": {"clips": [{"id": "c1", "takeId": "t1", "in": 0.0, "out": 8.0}]}, "scenes": [{"takes": [d_take.duplicate(true)]}]}
	var h_b: Dictionary = h_a.duplicate(true)
	h_b.scenes[0].takes[0].tracks[1]["keys"][0].note = "aparece na água"
	check(History.describe(h_a, h_b) == ["HIST_NOTE", "Peixe"], "histórico: comentário num keyframe")
	h_b = h_a.duplicate(true)
	h_b.scenes[0].takes[0].tracks[1]["keys"][0].pos = [9, 9, 9]
	check(History.describe(h_a, h_b) == ["HIST_ANIM", "Peixe"], "histórico: mexer no keyframe continua sendo keyframe")
	h_b = h_a.duplicate(true)
	h_b.sequence.clips[0].note = "abertura"
	check(History.describe(h_a, h_b) == ["HIST_SCENE_NOTE", ""], "histórico: descrição da cena")
	h_b = h_a.duplicate(true)
	h_b.cast = {"boat": {"desc": "bote"}}
	check(History.describe(h_a, h_b) == ["HIST_NOTE", "Barco"], "histórico: ficha do elemento")
	h_b = h_a.duplicate(true)
	h_b.direction = {"style": "2D"}
	check(History.describe(h_a, h_b) == ["HIST_DIRECTION", ""], "histórico: regras do filme")

	# escondido na cena
	var v_take := {"elements": [{"id": "a", "kind": "object"}, {"id": "c", "kind": "camera"}]}
	check(Direction.visible_take(v_take, {"hidden": ["a", "c"]}).elements.size() == 1 and v_take.elements.size() == 2, "escondido sai do roteiro sem mexer no take, e câmera fica")
	var e_a := {"id": "p", "sequence": {"clips": [{"id": "1", "takeId": "t"}]}, "scenes": [{"takes": [{"id": "t", "elements": [{"id": "a", "title": "Raffi"}], "tracks": []}]}]}
	var e_b: Dictionary = e_a.duplicate(true)
	e_b.sequence.clips[0].hidden = ["a"]
	check(History.describe(e_a, e_b) == ["HIST_HIDE", "Raffi"] and History.describe(e_b, e_a) == ["HIST_SHOW", "Raffi"], "histórico: escondeu e mostrou")

	# chat: o texto da resposta volta para a API sem ser reescrito
	var answer := '{"id":"m, \\"content\\":[1]","usage":{"content":[0]},"content": [{"type":"tool_use","input":{"cena":1,"t":1.50,"s":"} ] \\\\"}}] ,"stop_reason":"tool_use"}'
	check(ClaudeChat.raw_value(answer, "content") == '[{"type":"tool_use","input":{"cena":1,"t":1.50,"s":"} ] \\\\"}}]', "conteúdo da resposta é copiado byte a byte")
	check(ClaudeChat.raw_value(answer, "nada") == "" and ClaudeChat.raw_value('{"content": [1', "content") == "", "resposta incompleta não passa")
	var img := ClaudeChat._result("a", {"result": {"jpeg_base64": "QUJD", "cena": 1, "t": 0.5, "vista": "camera"}})
	check(img.content[0].source.data == "QUJD" and not img.has("is_error"), "foto da cena vira imagem no resultado")

	# cofre: a chave sai do arquivo só depois de guardada
	var real_settings := FileAccess.get_file_as_string(Secrets.SETTINGS) if FileAccess.file_exists(Secrets.SETTINGS) else ""
	var cf := ConfigFile.new()
	cf.set_value("ai", "claude_key", "sk-1")
	cf.set_value("ai", "mode", "claude")
	cf.save(Secrets.SETTINGS)
	check(Secrets.read("claude_key") == "sk-1", "sem cofre, lê do arquivo")
	Secrets.vault = FakeVault.new()
	Secrets.vault.broken = true
	check(Secrets.read("claude_key") == "sk-1" and "sk-1" in FileAccess.get_file_as_string(Secrets.SETTINGS), "cofre com erro: a chave continua no arquivo")
	Secrets.vault.broken = false
	check(Secrets.read("claude_key") == "sk-1" and not "sk-1" in FileAccess.get_file_as_string(Secrets.SETTINGS), "a chave passa para o cofre e sai do arquivo")
	check(Secrets.read("claude_key") == "sk-1" and "mode" in FileAccess.get_file_as_string(Secrets.SETTINGS), "depois vem do cofre, e o resto do arquivo fica")
	Secrets.write("claude_key", "")
	check(Secrets.read("claude_key") == "", "apagar a chave")
	Secrets.vault.free()
	Secrets.vault = null
	if real_settings == "":
		DirAccess.remove_absolute(Secrets.SETTINGS)
	else:
		FileAccess.open(Secrets.SETTINGS, FileAccess.WRITE).store_string(real_settings)

	# continuidade entre cenas
	var c_take := {"id": "t1", "sky": "#000000", "activeCameraId": "c", "tracks": [{"elementId": "c", "keys": [
			{"t": 0.0, "pos": [0, 1, 5], "rot": [0, 0, 0], "scale": [1, 1, 1], "lens": 35.0}, {"t": 4.0, "pos": [0, 1, 2], "rot": [0, 10, 0], "scale": [1, 1, 1], "lens": 50.0}]}],
		"elements": [{"id": "c", "kind": "camera", "title": "Câmera"}, {"id": "a", "kind": "object", "title": "Barco", "pos": [1, 0, 0]}]}
	var c_next: Dictionary = c_take.duplicate(true)
	c_next.id = "t2"
	c_next.tracks = []
	c_next.sky = "#ffffff"
	c_next.elements[1].pos = [3, 0, 0]
	var film := {"scenes": [{"takes": [c_take, c_next]}], "sequence": {"clips": [
		{"id": "1", "takeId": "t1", "in": 0.0, "out": 4.0}, {"id": "2", "takeId": "t2", "in": 0.0, "out": 4.0}]}}
	var clips: Array = film.sequence.clips
	check(Continuity.jumps(film, 1) == ["céu", "Câmera", "Barco"], "continuidade: aponta o que salta entre as cenas")
	Continuity.adopt(film)
	check(not Continuity.linked(clips, 1), "continuidade: projeto antigo com salto não é emendado sozinho")
	Continuity.join(film, 1)
	check(Continuity.jumps(film, 1).is_empty() and c_next.elements[1].pos == [1.0, 0.0, 0.0] and is_equal_approx(c_next.elements[0].props.lens, 50.0), "continuidade: emendar leva o fim de uma para o começo da outra")
	c_take.elements[1].pos = [2, 0, 0]
	check(Continuity.sync(film).is_empty() and Continuity.jumps(film, 1).is_empty(), "continuidade: mudar o fim da primeira leva a segunda junto")
	clips[1].hidden = ["a"]
	check(Continuity.sync(film).is_empty(), "continuidade: esconder um elemento não vira salto")
	clips[1].erase("hidden")
	c_next.elements[1].pos = [9, 0, 0]
	var broke := Continuity.sync(film)
	check(broke.size() == 1 and broke[0].what == ["Barco"] and c_next.elements[1].pos == [9, 0, 0], "continuidade: mexer no começo da segunda é apontado, não sobrescrito")
	var split := {"scenes": film.scenes, "sequence": {"clips": [{"id": "1", "takeId": "t1", "in": 0.0, "out": 2.0},
		{"id": "2", "takeId": "t1", "in": 2.0, "out": 4.0, "continues": "1"}]}}
	check(Continuity.jumps(split, 1).is_empty() and Continuity.sync(split).is_empty(), "continuidade: cena cortada em duas já é contínua")

	_test_zip_plan()
	_test_corrections()
	_test_data_migration()
	print("%d falha(s)" % failures)
	quit(1 if failures > 0 else 0)


func _test_data_migration() -> void:
	var root := "user://teste-mudanca"
	var from := root.path_join("antiga")
	var to := root.path_join("nova")
	for d in [from.path_join("Projetos"), from.path_join("logs"), to.path_join("Projetos")]:
		DirAccess.make_dir_recursive_absolute(d)
	var files := {from + "/Projetos/a.cenaria": "a", from + "/Projetos/b.cenaria": "velho", to + "/Projetos/b.cenaria": "novo",
		from + "/settings.cfg": "s", from + "/logs/x.log": "x"}
	for f in files:
		FileAccess.open(f, FileAccess.WRITE).store_string(files[f])
	load("res://scripts/core/data_migration.gd").move(from, to)
	check(FileAccess.get_file_as_string(to + "/Projetos/a.cenaria") == "a" and FileAccess.get_file_as_string(to + "/settings.cfg") == "s", "pasta antiga: projetos e ajustes vão para a nova")
	check(FileAccess.get_file_as_string(to + "/Projetos/b.cenaria") == "novo" and FileAccess.get_file_as_string(from + "/Projetos/b.cenaria") == "velho", "pasta antiga: nada é sobrescrito")
	check(not FileAccess.file_exists(to + "/logs/x.log"), "pasta antiga: logs ficam para trás")
	for f in [from + "/Projetos/b.cenaria", from + "/logs/x.log", to + "/Projetos/a.cenaria", to + "/Projetos/b.cenaria", to + "/settings.cfg",
			from + "/Projetos", from + "/logs", to + "/Projetos", from, to, root]:
		DirAccess.remove_absolute(f)


func _test_corrections() -> void:
	var data := {}
	Corrections.set_video(data, {"id": "v1", "duration": 40.0})
	Corrections.add(data, "b", 30.0, 30.0, "look", "  depois  ")
	Corrections.add(data, "a", 12.0, 10.0, "x", "antes", Rect2(0.9, 0.9, 0.5, 0.5))
	var list := Corrections.items(data)
	check(list.map(func(i): return i.id) == ["a", "b"] and list[0].start == 10.0 and list[0].end == 12.0, "correções: em ordem de tempo, trecho direito")
	check(list[0].type == "look" and list[1].text == "depois" and abs(list[0].area[2] - 0.1) < 0.001 and list[1].area == [], "correções: área contida no quadro")
	var plan := [{"index": 1, "start": 0.0, "end": 10.0}, {"index": 2, "start": 10.0, "end": 20.0}, {"index": 3, "start": 20.0, "end": 30.0}]
	check(Corrections.affected(plan, list) == {2: [1], 3: [2]}, "correções: a emenda pertence à tomada que começa; o fim do filme, à última")
	check(Corrections.affected(plan, [{"start": 5.0, "end": 25.0}]).keys() == [1, 2, 3], "correções: um trecho afeta todas as tomadas que cruza")
	check(Corrections.matches(40.0, 40.8) and not Corrections.matches(65.8, 30.0), "correções: só alinha com o filme 3D de duração parecida")
	Corrections.set_video(data, {"id": "v2"})
	check(data.corrections.round == 2 and Corrections.items(data).is_empty(), "correções: vídeo novo abre outra rodada")
	check(Corrections.aspect_of(540, 960, "16:9") == "9:16" and Corrections.aspect_of(0, 0, "1:1") == "1:1", "correções: proporção tirada do vídeo")


func _test_zip_plan() -> void:
	var h3: Dictionary = Shots.profiles()[0]
	check(Shots.gen_frames(100, h3) == 124 and Shots.gen_frames(124, h3) == 124 and Shots.gen_frames(125, h3) == 141, "zip: quadros na grade 17k+5, com mínimo")
	var sizes := [Shots.size("16:9", h3), Shots.size("9:16", h3)]
	check(sizes == [Vector2i(1344, 768), Vector2i(768, 1344)], "zip: tamanho do H3 (%s)" % [sizes])
	var take := {"id": "t1", "activeCameraId": "", "elements": [], "tracks": []}
	var long := {"clip": {"id": "a", "takeId": "t1", "in": 0.0, "out": 40.0}, "take": take, "start": 0.0}
	var shots := Shots.plan([long], h3)
	check(shots.size() == 3 and shots.map(func(s): return s.join) == ["start", "continue", "continue"], "zip: cena longa vira três tomadas emendadas")
	var sum := 0
	for s in shots:
		sum += s.frames
	check(sum == 960 and shots.all(func(s): return s.frames <= 362), "zip: as tomadas somam os quadros do filme")
	var a := {"clip": {"id": "a", "takeId": "t1", "in": 0.0, "out": 2.0}, "take": take, "start": 0.0}
	var b := {"clip": {"id": "b", "takeId": "t1", "in": 2.0, "out": 4.0, "continues": "a"}, "take": take, "start": 2.0}
	var c := {"clip": {"id": "c", "takeId": "t1", "in": 0.0, "out": 2.0}, "take": take, "start": 4.0}
	shots = Shots.plan([a, b, c], h3)
	check(shots.size() == 2 and shots[0].pieces.size() == 2 and shots[1].join == "cut", "zip: cenas curtas sem corte são juntadas, corte separa")
	var cut := Shots.scenes_of(shots[0], [a, b, c])
	check(cut.size() == 2 and cut[1].start == 2.0 and b.start == 2.0 and cut[1].clip.out == 4.0, "zip: tempos da tomada começam em zero")
	var data := {"cast": {"e1": {"refs": ["r.png", "../x.png"]}}}
	check(ProjectFile.ref_paths(data) == ["user://referencias/r.png", "user://referencias/x.png"], "zip: referências ficam na pasta delas")
