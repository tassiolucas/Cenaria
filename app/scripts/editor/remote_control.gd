class_name RemoteControl
extends RefCounted
## Comandos que o conector do Claude pode dar ao editor. Cada comando valida o que recebe, mexe no
## projeto pelos mesmos caminhos da interface e vira um passo do histórico: Desfazer volta.
## Tempos ("t") são sempre em segundos a partir do começo da cena; cenas são contadas a partir de 1.

const KINDS := ["object", "character", "camera", "light"]
const LIGHTS := ["spot", "point", "sun"]
const MAX_TEXT := 4000
const MAX_KEYS := 200

var ed   # editor_main


func _init(editor) -> void:
	ed = editor


static func err(text: String) -> Dictionary:
	return {"error": text}


func run(cmd: String, args: Dictionary) -> Dictionary:
	if ed.recorder.recording or ed.exporting:
		return err("O Cenaria está gravando. Tente de novo quando terminar.")
	if ed.playing:
		ed._toggle_play()
	match cmd:
		"ver_projeto": return {"result": _project()}
		"ver_roteiro": return {"result": Direction.markdown(ed._direction_doc("film", "filme.mp4"))}
		"ver_imagem": return await _image(args)
	# daqui para baixo mexe no projeto: fecha antes o que a pessoa estava fazendo, num passo separado
	ed._history_commit()
	var before: Dictionary = Project.data.duplicate(true)
	var r: Dictionary
	match cmd:
		"criar_objeto": r = _create_object(args)
		"criar_elemento": r = _create_element(args)
		"editar_elemento": r = _edit(args)
		"animar_elemento": r = _animate(args)
		"descrever_elemento": r = _describe(args)
		"apagar_elemento": r = _delete(args)
		"criar_cena": r = _scene_new(args)
		"editar_cena": r = _scene_edit(args)
		"apagar_cena": r = _scene_del(args)
		"regras_do_filme": r = _rules(args)
		"desfazer":
			if not ed.history.can_undo():
				return err("Não há nada para desfazer.")
			ed._undo()
			return {"result": "Desfeito."}
		_: return err("comando desconhecido: " + cmd)
	if not r.has("error"):
		var broken := Continuity.sync(Project.data)
		if not broken.is_empty():
			# pela IA, uma cena contínua só vira corte quando isso é pedido: a mudança é desfeita
			var keep: String = ed._cur_clip().id
			Project.data = before
			ed.sel_clip = -1
			for i in ed._clips().size():
				if ed._clips()[i].id == keep:
					ed.sel_clip = i
			Project.select_take(ed._clips()[max(ed.sel_clip, 0)].takeId)
			ed._rebuild_all()
			var b: Dictionary = broken[0]
			return err(("Nada mudou: a cena %d continua a cena %d sem corte e isso mudaria o começo dela (%s). "
				+ "Para mover algo, use animar_elemento com o primeiro keyframe depois de t = 0, ou mude o fim da cena %d. "
				+ "Se a pessoa quer um corte ali, use antes editar_cena com continua = false.")
				% [b.index + 1, b.index, ", ".join(PackedStringArray(b.what)), b.index])
		ed._rebuild_all()
		ed._changed()
		ed._history_commit()
	return r


# ---------------------------------------------------------------- entrada

## Vetor [x, y, z] com números finitos, ou null.
static func vec(v):
	if not v is Array or v.size() != 3:
		return null
	for n in v:
		if not (n is float or n is int) or is_nan(n) or is_inf(n) or abs(n) > 5000.0:
			return null
	return Vector3(v[0], v[1], v[2])


static func num(v) -> bool:
	return (v is float or v is int) and not is_nan(v) and not is_inf(v)


static func text(v) -> String:
	return String(v).strip_edges().left(MAX_TEXT) if v is String else ""


## Entra na cena pedida (ou fica na atual). Devolve "" ou o erro.
func _go(args: Dictionary) -> String:
	var n = args.get("cena")
	if n != null:
		if not num(n) or int(n) < 1 or int(n) > ed._clips().size():
			return "cena inválida: o filme tem %d" % ed._clips().size()
		if int(n) - 1 != ed.sel_clip:
			ed._enter_clip(int(n) - 1)
			ed._scrub(float(ed._cur_clip()["in"]))
	var t = args.get("t")
	if t != null:
		if not num(t) or t < 0 or t > ed._clip_len(ed._cur_clip()) + 0.001:
			return "t fora da cena (0 a %.1f s)" % ed._clip_len(ed._cur_clip())
		ed._scrub(float(ed._cur_clip()["in"]) + float(t))
	return ""


func _find(args: Dictionary) -> Dictionary:
	return Project.find_element(String(args.get("id", "")))


## Lê pos, rot, scale, lens e look_at. Devolve {"error"} ou os valores que vieram.
func _values(args: Dictionary, base: Dictionary, is_camera: bool) -> Dictionary:
	var out := {}
	for f in ["pos", "rot", "scale"]:
		if args.get(f) != null:
			var v = vec(args[f])
			if v == null:
				return err("%s precisa ser [x, y, z] em números" % f)
			if f == "scale" and (v.x < 0.001 or v.y < 0.001 or v.z < 0.001):
				return err("scale precisa ser maior que zero")
			out[f] = v
	if args.get("look_at") != null:
		var target = vec(args.look_at)
		if target == null:
			return err("look_at precisa ser [x, y, z] em números")
		var dir: Vector3 = target - out.get("pos", base.pos)
		if dir.length() < 0.001:
			return err("look_at está no mesmo lugar do elemento")
		var up := Vector3.UP if abs(dir.normalized().y) < 0.999 else Vector3.FORWARD
		out.rot = Basis.looking_at(dir, up).get_euler() * 180.0 / PI
	if args.get("lens") != null:
		if not is_camera:
			return err("lens só vale para câmera")
		if not num(args.lens) or args.lens < 8 or args.lens > 400:
			return err("lens precisa estar entre 8 e 400 mm")
		out.lens = float(args.lens)
	return out


static func _color(args: Dictionary) -> String:
	return String(args.get("color", "")) if Color.html_is_valid(String(args.get("color", ""))) else ""


# ---------------------------------------------------------------- leitura

func _project() -> Dictionary:
	var rules: Dictionary = Project.data.get("direction", {})
	var scenes := []
	var clips: Array = ed._clips()
	for i in clips.size():
		var c: Dictionary = clips[i]
		var take := Project.find_take(c.takeId)
		var keys := {}
		for trk in take.tracks:
			keys[trk.elementId] = trk["keys"]
		var els := []
		for el in take.elements:
			var e := {"id": el.id, "title": el.get("title", ""), "kind": el.kind, "pos": el.get("pos", [0, 0, 0]),
				"rot": el.get("rot", [0, 0, 0]), "scale": el.get("scale", [1, 1, 1]), "color": el.get("color", "")}
			if el.kind == "camera":
				e.lens = el.get("props", {}).get("lens", 35.0)
				e.records = el.id == Direction.active_camera(take).get("id", "")
			if c.get("hidden", []).has(el.id):
				e.hidden = true
			var sheet: Dictionary = ed._sheet(el.id)
			if not sheet.is_empty():
				e.sheet = sheet
			if ed.world.nodes.has(el.id) and c.takeId == Project.current_take_id and el.kind in Direction.SEEN:
				var b: AABB = ed.world.local_aabb(el.id)
				e.size_m = Anim.arr(b.size)
			var ks := []
			for k in keys.get(el.id, []):
				var out: Dictionary = k.duplicate(true)
				out.t = snappedf(float(k.t) - float(c["in"]), 0.01)
				ks.append(out)
			if not ks.is_empty():
				e.keyframes = ks
			els.append(e)
		scenes.append({"cena": i + 1, "continua": Continuity.linked(clips, i), "duration": snappedf(ed._clip_len(c), 0.01), "note": String(c.get("note", "")), "sky": take.get("sky", ""), "elements": els})
	return {"name": Project.data.get("name", ""), "aspect": ed.aspect, "current_scene": ed.sel_clip + 1,
		"style": String(rules.get("style", "")), "never": String(rules.get("never", "")), "scenes": scenes}


## Foto da cena: pela câmera que grava, de cima ou como a pessoa está vendo.
func _image(args: Dictionary) -> Dictionary:
	var e := _go(args)
	if e != "":
		return err(e)
	var view := String(args.get("vista", "camera"))
	var cam := Project.active_camera()
	var size := Recorder.output_size(ed.aspect, 540)
	var orbit: OrbitCam = ed.orbit
	var saved := [orbit.pivot, orbit.yaw, orbit.pitch, orbit.distance]
	match view:
		"camera":
			if cam.is_empty():
				return err("A cena não tem câmera.")
		"cima":
			# enquadra o que importa: o que não está travado nem é cenário gigante (mar, chão)
			var box := AABB()
			var first := true
			for el in Project.current_take().elements:
				var b := SceneWorld.world_aabb(ed.world.nodes[el.id])
				if el.get("locked", false) or ed._is_hidden(el.id) or max(b.size.x, b.size.z) > 60.0:
					continue
				box = b if first else box.merge(b)
				first = false
			var width: float = max(box.size.x, box.size.z) * 1.15
			var center := box.get_center()
			if args.get("centro") != null:
				var at = vec(args.centro)
				if at == null:
					return err("centro precisa ser [x, y, z] em números")
				center = at
				width = 12.0
			if args.get("largura") != null:
				if not num(args.largura) or args.largura <= 0:
					return err("largura precisa ser maior que zero")
				width = float(args.largura)
			orbit.pivot = center
			orbit.yaw = 0.0
			orbit.pitch = deg_to_rad(-89.0)
			orbit.distance = clamp(width * 0.5 / tan(deg_to_rad(ed.editor_camera.fov * 0.5)), 1.0, OrbitCam.MAX_DISTANCE)
			size = Vector2i(800, 800)
		"livre":
			size = Vector2i(960, 720)
		_:
			return err("vista precisa ser camera, cima ou livre")
	var was_view: bool = ed.view_camera
	ed.view_camera = view == "camera"
	ed.exporting = true   # tira a legenda e trava outros comandos enquanto fotografa
	var path := OS.get_user_data_dir().path_join("conector_vista.jpg")
	var shoot := func(_t: float) -> void:
		ed.world.apply_time(Project.current_take(), ed.time)
		ed.world.set_gizmos_visible(view == "cima", false)
		if view == "camera":
			ed.world.cams[cam.id].current = true
		else:
			ed.editor_camera.global_transform = orbit.xform()
			ed.editor_camera.current = true
	var n: int = await ed.recorder.stills(ed.sub_viewport, shoot, [{"t": 0.0, "path": path}], size)
	ed.exporting = false
	ed.view_camera = was_view
	orbit.pivot = saved[0]
	orbit.yaw = saved[1]
	orbit.pitch = saved[2]
	orbit.distance = saved[3]
	ed._apply_view()
	ed._apply_time()
	if ed.status_label != null:
		ed.status_label.text = ""
	if n != 1:
		return err("Não consegui fotografar a cena.")
	var bytes := FileAccess.get_file_as_bytes(path)
	DirAccess.remove_absolute(path)
	return {"result": {"jpeg_base64": Marshalls.raw_to_base64(bytes), "cena": ed.sel_clip + 1,
		"t": snappedf(ed.time - float(ed._cur_clip()["in"]), 0.01), "vista": view}}


# ---------------------------------------------------------------- elementos

func _place(el: Dictionary, args: Dictionary) -> String:
	var v := _values(args, {"pos": Vector3.ZERO}, el.kind == "camera")
	if v.has("error"):
		return v.error
	el.pos = Anim.arr(v.get("pos", Vector3.ZERO))
	el.rot = Anim.arr(v.get("rot", Vector3.ZERO))
	el.scale = Anim.arr(v.get("scale", Vector3.ONE))
	if v.has("lens"):
		el.props.lens = v.lens
	return ""


func _create_object(args: Dictionary) -> Dictionary:
	var e := _go({"cena": args.get("cena")})
	if e != "":
		return err(e)
	var model := AiPanel.parse_model(JSON.stringify({"name": args.get("title", ""), "parts": args.get("parts")}))
	if model.error != "":
		return err("parts: " + model.error)
	var el := {"kind": "object", "shape": "parts", "title": model.name, "color": "#9aa5b1", "props": {"parts": model.parts, "prompt": ""}}
	e = _place(el, args)
	if e != "":
		return err(e)
	Project.add_element(el)
	return {"result": {"id": el.id, "title": el.title, "parts": model.parts.size(), "ignored_parts": args.parts.size() - model.parts.size()}}


func _create_element(args: Dictionary) -> Dictionary:
	var e := _go({"cena": args.get("cena")})
	if e != "":
		return err(e)
	var kind := String(args.get("kind", ""))
	if not kind in ["character", "camera", "light"]:
		return err("kind precisa ser character, camera ou light (objetos: criar_objeto)")
	var title := text(args.get("title")).left(60)
	if title == "":
		return err("falta o title")
	var el := {"kind": kind, "title": title, "color": _color(args), "props": {}}
	if el.color == "":
		el.color = "#fff1d6" if kind == "light" else "#e07a5f"
	if kind == "camera":
		el.props.lens = 35.0
	elif kind == "light":
		var type := String(args.get("light_type", "spot"))
		if not type in LIGHTS:
			return err("light_type precisa ser spot, point ou sun")
		el.props = {"type": type, "energy": clamp(float(args.energy), 0.0, 20.0) if num(args.get("energy")) else 1.5, "range": 15.0, "angle": 40.0}
	e = _place(el, args)
	if e != "":
		return err(e)
	Project.add_element(el)
	if kind == "camera" and (args.get("records") == true or Project.cameras().size() == 1):
		Project.current_take().activeCameraId = el.id
	return {"result": {"id": el.id, "title": title}}


func _edit(args: Dictionary) -> Dictionary:
	var e := _go({"cena": args.get("cena")})
	if e != "":
		return err(e)
	var el := _find(args)
	if el.is_empty():
		return err("não achei esse id nesta cena")
	if args.get("hidden") == true and el.kind == "camera":
		return err("câmera não se esconde")
	var v := _values(args, Anim.sample(el, [], 0.0), el.kind == "camera")
	if v.has("error"):
		return v
	if not v.is_empty() and not Project.keys_for(el.id).is_empty():
		return err("este elemento tem keyframes: use animar_elemento para mudar posição, rotação, tamanho ou lente")
	if args.get("color") != null and _color(args) == "":
		return err("color precisa ser como #aabbcc")
	for f in ["pos", "rot", "scale"]:
		if v.has(f):
			el[f] = Anim.arr(v[f])
	if v.has("lens"):
		el.props = el.get("props", {})
		el.props.lens = v.lens
	if text(args.get("title")) != "":
		el.title = text(args.title).left(60)
	if args.get("color") != null:
		el.color = _color(args)
	if args.get("hidden") is bool and el.kind != "camera" and args.hidden != ed._is_hidden(el.id):
		ed._toggle_hidden(el.id)
	if args.get("records") == true and el.kind == "camera":
		Project.current_take().activeCameraId = el.id
	return {"result": "Pronto."}


## Grava keyframes. replace=true troca todos os da cena; senão junta aos que existem.
func _animate(args: Dictionary) -> Dictionary:
	var e := _go({"cena": args.get("cena")})
	if e != "":
		return err(e)
	var el := _find(args)
	if el.is_empty():
		return err("não achei esse id nesta cena")
	var list = args.get("keyframes")
	if not list is Array or list.size() > MAX_KEYS:
		return err("keyframes precisa ser uma lista de até %d itens" % MAX_KEYS)
	var clip: Dictionary = ed._cur_clip()
	var t_in := float(clip["in"])
	var t_out := float(clip.out)
	var keys := Project.keys_for(el.id).duplicate(true)
	if args.get("replace") == true:
		keys = keys.filter(func(k): return float(k.t) < t_in - Anim.SAME_TIME or float(k.t) > t_out + Anim.SAME_TIME)
	# numa cena que continua a anterior, o começo fica preso onde a outra parou
	var first_t: float = snappedf(t_in, 0.01)
	if Continuity.linked(ed._clips(), ed.sel_clip) and not list.is_empty() and Anim.key_at(keys, first_t) < 0:
		var now := Anim.sample(el, Project.keys_for(el.id), first_t)
		var start := {"t": first_t, "pos": Anim.arr(now.pos), "rot": Anim.arr(now.rot), "scale": Anim.arr(now.scale)}
		if el.kind == "camera":
			start.lens = now.lens
		Anim.set_key(keys, start)
	# valida tudo antes de mexer: ou entra a lista inteira, ou nada muda
	for i in list.size():
		var k = list[i]
		if not k is Dictionary or not num(k.get("t")) or k.t < 0 or k.t > t_out - t_in + 0.001:
			return err("keyframe %d: t precisa estar entre 0 e %.1f" % [i + 1, t_out - t_in])
		var t: float = snappedf(t_in + float(k.t), 0.01)
		var base := Anim.sample(el, keys, t)
		var v := _values(k, base, el.kind == "camera")
		if v.has("error"):
			return err("keyframe %d: %s" % [i + 1, v.error])
		base.merge(v, true)
		var key := {"t": t, "pos": Anim.arr(base.pos), "rot": Anim.arr(base.rot), "scale": Anim.arr(base.scale)}
		if el.kind == "camera":
			key.lens = base.lens
		if k.get("note") is String:
			key.note = text(k.note)
		Anim.set_key(keys, key)
	var live := Project.keys_for(el.id, true)
	live.assign(keys)
	return {"result": {"keyframes": keys.size()}}


func _describe(args: Dictionary) -> Dictionary:
	var e := _go({"cena": args.get("cena")})
	if e != "":
		return err(e)
	var el := _find(args)
	if el.is_empty():
		return err("não achei esse id nesta cena")
	var sheet: Dictionary = ed._sheet(el.id, true)
	for f in ["desc", "never"]:
		if args.get(f) is String:
			if text(args[f]) == "":
				sheet.erase(f)
			else:
				sheet[f] = text(args[f])
	if sheet.is_empty():
		Project.data.cast.erase(el.id)
	return {"result": "Ficha gravada (vale para o filme inteiro)."}


func _delete(args: Dictionary) -> Dictionary:
	var e := _go({"cena": args.get("cena")})
	if e != "":
		return err(e)
	var el := _find(args)
	if el.is_empty():
		return err("não achei esse id nesta cena")
	Project.remove_element(el.id)
	return {"result": "Apagado: %s. Dá para desfazer." % el.get("title", "")}


# ---------------------------------------------------------------- cenas e filme

func _scene_new(args: Dictionary) -> Dictionary:
	var e := _go({"cena": args.get("depois_da_cena")})
	if e == "":
		e = _scene_problem(args)
	if e != "":
		return err(e)
	ed._scene_add("empty" if args.get("vazia") == true else "after")
	var sky = args.get("sky")
	if sky != null:
		Continuity.cut(ed._cur_clip())   # céu novo é pedido de corte
	return _scene_edit({"cena": ed.sel_clip + 1, "duration": args.get("duration"), "note": args.get("note"), "sky": sky})


static func _scene_problem(args: Dictionary) -> String:
	var d = args.get("duration")
	if d != null and (not num(d) or d < 0.2 or d > 120):
		return "duration precisa estar entre 0.2 e 120 s"
	if args.get("sky") != null and not Color.html_is_valid(String(args.sky)):
		return "sky precisa ser como #aabbcc"
	return ""


func _scene_edit(args: Dictionary) -> Dictionary:
	var e := _go({"cena": args.get("cena")})
	if e == "":
		e = _scene_problem(args)
	if e != "":
		return err(e)
	var clip: Dictionary = ed._cur_clip()
	if args.get("continua") is bool:
		if not args.continua:
			Continuity.cut(clip)
		elif ed.sel_clip == 0:
			return err("a primeira cena não tem anterior para continuar")
		else:
			Continuity.join(Project.data, ed.sel_clip)
	if args.get("duration") != null:
		ed._clip_retime(clip, float(clip["in"]) + float(args.duration))
	if args.get("note") is String:
		if text(args.note) == "":
			clip.erase("note")
		else:
			clip.note = text(args.note)
	if args.get("sky") != null:
		Project.current_take().sky = String(args.sky)
	return {"result": {"cena": ed.sel_clip + 1, "duration": snappedf(ed._clip_len(clip), 0.01),
		"continua": Continuity.linked(ed._clips(), ed.sel_clip)}}


func _scene_del(args: Dictionary) -> Dictionary:
	if ed._clips().size() <= 1:
		return err("o filme precisa ter pelo menos uma cena")
	if args.get("cena") == null:
		return err("falta o número da cena")
	var e := _go({"cena": args.cena})
	if e != "":
		return err(e)
	ed._scene_delete()
	return {"result": "Cena apagada. Dá para desfazer."}


func _rules(args: Dictionary) -> Dictionary:
	var rules: Dictionary = Project.data.get("direction", {})
	for f in ["style", "never"]:
		if args.get(f) is String:
			if text(args[f]) == "":
				rules.erase(f)
			else:
				rules[f] = text(args[f])
	if rules.is_empty():
		Project.data.erase("direction")
	else:
		Project.data.direction = rules
	return {"result": "Regras do filme gravadas."}
