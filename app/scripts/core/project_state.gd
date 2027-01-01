extends Node
## Estado do projeto aberto: cenas, takes e elementos.
## Salvo em JSON versionado (schemaVersion), igual no aparelho e no SpaceCloud.

signal project_changed
signal take_changed(take_id: String)

const SCHEMA_VERSION := 1

var data: Dictionary = {}
var current_scene_id := ""
var current_take_id := ""


func _init() -> void:
	# roda antes de qualquer leitura de user:// (este é o primeiro nó do app)
	DataMigration.run()


func _ready() -> void:
	if data.is_empty():
		new_project("Projeto sem título")


static func uid() -> String:
	var bytes := Crypto.new().generate_random_bytes(16)
	bytes[6] = (bytes[6] & 0x0f) | 0x40
	bytes[8] = (bytes[8] & 0x3f) | 0x80
	var h := bytes.hex_encode()
	return "%s-%s-%s-%s-%s" % [h.substr(0, 8), h.substr(8, 4), h.substr(12, 4), h.substr(16, 4), h.substr(20, 12)]


func new_project(project_name: String) -> void:
	var take := _empty_take(1, "")
	var scene := {"id": uid(), "name": "Cena 1", "takes": [take]}
	data = {
		"schemaVersion": SCHEMA_VERSION,
		"id": uid(),
		"name": project_name,
		"assets": [],
		"scenes": [scene],
		"sequence": {"clips": [], "audio": []},
	}
	current_scene_id = scene.id
	current_take_id = take.id
	project_changed.emit()


func _empty_take(number: int, source_take_id: String) -> Dictionary:
	return {
		"id": uid(),
		"number": number,
		"sourceTakeId": source_take_id,
		"duration": 5.0,
		"activeCameraId": "",
		"chosen": false,
		"elements": [],   # objetos, personagens, luzes, câmeras
		"tracks": [],     # keyframes e caminhos
		"recordings": [],
	}


func current_scene() -> Dictionary:
	for s in data.scenes:
		if s.id == current_scene_id:
			return s
	return {}


func current_take() -> Dictionary:
	return find_take(current_take_id)


func find_take(take_id: String) -> Dictionary:
	for s in data.scenes:
		for t in s.takes:
			if t.id == take_id:
				return t
	return {}


## Duplica um take: copia estado e animações para um take novo da mesma cena.
## Os ids dos elementos se mantêm, para a IA e as máscaras reconhecerem o mesmo objeto entre takes.
func duplicate_take(take_id: String) -> Dictionary:
	for s in data.scenes:
		for i in s.takes.size():
			var t: Dictionary = s.takes[i]
			if t.id != take_id:
				continue
			var copy: Dictionary = t.duplicate(true)
			copy.id = uid()
			copy.number = _next_take_number(s)
			copy.sourceTakeId = t.id
			copy.chosen = false
			copy.recordings = []
			s.takes.append(copy)
			current_take_id = copy.id
			take_changed.emit(copy.id)
			project_changed.emit()
			return copy
	return {}


## Take novo que continua de onde `source_id` está no tempo `at`: mesmos elementos (e ids),
## parados onde estavam naquele instante, sem keyframes. Com `stage_only`, leva só câmeras e luzes.
func new_take(source_id: String, at: float, stage_only := false) -> Dictionary:
	for s in data.scenes:
		for src in s.takes:
			if src.id != source_id:
				continue
			var take := _empty_take(_next_take_number(s), src.id)
			take.duration = 4.0
			take.activeCameraId = src.get("activeCameraId", "")
			if src.has("sky"):
				take.sky = src.sky
			var keys := {}
			for trk in src.tracks:
				keys[trk.elementId] = trk.keys
			for el in src.elements:
				if stage_only and el.kind != "camera" and el.kind != "light":
					continue
				var copy: Dictionary = el.duplicate(true)
				var v := Anim.sample(el, keys.get(el.id, []), at)
				copy.pos = Anim.arr(v.pos)
				copy.rot = Anim.arr(v.rot)
				copy.scale = Anim.arr(v.scale)
				if el.kind == "camera":
					copy.props = copy.get("props", {})
					copy.props.lens = v.lens
				take.elements.append(copy)
			s.takes.append(take)
			project_changed.emit()
			return take
	return {}


func remove_take(take_id: String) -> void:
	for s in data.scenes:
		s.takes = s.takes.filter(func(t): return t.id != take_id)
	project_changed.emit()


func _next_take_number(scene: Dictionary) -> int:
	var n := 0
	for t in scene.takes:
		n = max(n, int(t.number))
	return n + 1


func add_element(element: Dictionary) -> Dictionary:
	var take := current_take()
	if not element.has("id"):
		element.id = uid()
	take.elements.append(element)
	project_changed.emit()
	return element


func find_element(element_id: String) -> Dictionary:
	for e in current_take().get("elements", []):
		if e.id == element_id:
			return e
	return {}


func remove_element(element_id: String) -> void:
	var take := current_take()
	take.elements = take.elements.filter(func(e): return e.id != element_id)
	take.tracks = take.tracks.filter(func(trk): return trk.elementId != element_id)
	if take.activeCameraId == element_id:
		take.activeCameraId = ""
	project_changed.emit()


## Chaves de animação de um elemento no take atual (lista vazia se não tem).
func keys_for(element_id: String, create := false) -> Array:
	var take := current_take()
	for trk in take.tracks:
		if trk.elementId == element_id:
			return trk.keys
	if create:
		var track := {"elementId": element_id, "keys": []}
		take.tracks.append(track)
		return track.keys
	return []


func cameras() -> Array:
	return current_take().get("elements", []).filter(func(e): return e.kind == "camera")


## Câmera que grava: a escolhida no take, ou a primeira.
func active_camera() -> Dictionary:
	var cams := cameras()
	for c in cams:
		if c.id == current_take().get("activeCameraId", ""):
			return c
	return cams[0] if not cams.is_empty() else {}


func select_take(take_id: String) -> void:
	for s in data.scenes:
		for t in s.takes:
			if t.id == take_id:
				current_scene_id = s.id
				current_take_id = take_id
				take_changed.emit(take_id)
				project_changed.emit()
				return


func to_json() -> String:
	return JSON.stringify(data, "  ")


## Carrega um projeto. Retorna "" em caso de sucesso ou a mensagem de erro.
func load_json(text: String) -> String:
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return "JSON inválido"
	if int(parsed.get("schemaVersion", 0)) != SCHEMA_VERSION:
		return "versão de projeto não suportada: %s" % parsed.get("schemaVersion")
	if typeof(parsed.get("scenes")) != TYPE_ARRAY or parsed.scenes.is_empty():
		return "projeto sem cenas"
	for sc in parsed.scenes:
		if typeof(sc) != TYPE_DICTIONARY or typeof(sc.get("takes")) != TYPE_ARRAY or sc.takes.is_empty():
			return "projeto com cena vazia"
	data = parsed
	current_scene_id = data.scenes[0].id
	current_take_id = data.scenes[0].takes[0].id
	project_changed.emit()
	return ""


func save_to(path: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(to_json())
	return OK


func load_from(path: String) -> String:
	if not FileAccess.file_exists(path):
		return "arquivo não encontrado"
	return load_json(FileAccess.get_file_as_string(path))
