class_name Continuity
extends RefCounted
## Continuidade entre cenas do filme. Uma cena pode continuar a anterior sem corte
## (clip.continues = id da cena anterior): o primeiro quadro dela tem que seguir do último da outra,
## com a mesma câmera, os mesmos elementos no mesmo lugar, o mesmo céu e a mesma luz.
## Quem entra, sai ou é escondido não conta: só o que aparece nas duas precisa estar igual.
## Funções puras sobre os dados do projeto.

const POS_TOL := 0.005      # m (e fator de escala)
const ROT_TOL := 0.2        # graus
const LENS_TOL := 0.1       # mm


static func take_of(data: Dictionary, take_id: String) -> Dictionary:
	for s in data.get("scenes", []):
		for t in s.takes:
			if t.id == take_id:
				return t
	return {}


## Retrato do que a cena mostra no tempo t (tempo do take).
static func state(take: Dictionary, clip: Dictionary, t: float) -> Dictionary:
	var keys := {}
	for trk in take.get("tracks", []):
		keys[trk.elementId] = trk["keys"]
	var cam := Direction.active_camera(take)
	var out := {"cam": String(cam.get("id", "")), "sky": String(take.get("sky", "")), "els": {}}
	var hidden: Array = clip.get("hidden", [])
	for el in take.get("elements", []):
		if (el.kind == "camera" and el.id != out.cam) or (el.kind != "camera" and hidden.has(el.id)):
			continue
		var v := Anim.sample(el, keys.get(el.id, []), t)
		var e := {"title": String(el.get("title", "")), "kind": el.kind, "pos": Anim.arr(v.pos), "rot": Anim.arr(v.rot)}
		if el.kind == "camera":
			e.lens = v.lens
		else:
			e.color = String(el.get("color", ""))
			if el.kind == "light":
				e.light = el.get("props", {}).duplicate()
			else:
				e.scale = Anim.arr(v.scale)
		out.els[el.id] = e
	return out


## Nomes do que difere entre dois retratos ("" nunca entra; lista vazia = contínuo).
static func diff(a: Dictionary, b: Dictionary) -> Array:
	var out := []
	if a.cam != b.cam:
		out.append("câmera que grava")
	if a.sky != b.sky:
		out.append("céu")
	for id in a.els:
		if not b.els.has(id):
			continue
		var x: Dictionary = a.els[id]
		var y: Dictionary = b.els[id]
		var qx := Quaternion.from_euler(Anim.v3(x.rot) * PI / 180.0)
		var qy := Quaternion.from_euler(Anim.v3(y.rot) * PI / 180.0)
		var same: bool = Anim.v3(x.pos).distance_to(Anim.v3(y.pos)) <= POS_TOL and rad_to_deg(qx.angle_to(qy)) <= ROT_TOL \
			and Anim.v3(x.get("scale", [1, 1, 1])).distance_to(Anim.v3(y.get("scale", [1, 1, 1]))) <= POS_TOL \
			and absf(float(x.get("lens", 0.0)) - float(y.get("lens", 0.0))) <= LENS_TOL \
			and String(x.get("color", "")) == String(y.get("color", "")) and _same_light(x.get("light", {}), y.get("light", {}))
		if not same:
			out.append(String(y.title))
	return out


static func _same_light(a: Dictionary, b: Dictionary) -> bool:
	for k in ["type", "energy", "range", "angle"]:
		if str(a.get(k, "")) != str(b.get(k, "")) and not (a.has(k) and b.has(k) and k != "type" and is_equal_approx(float(a[k]), float(b[k]))):
			return false
	return true


## A cena i está marcada para continuar a que vem antes dela?
static func linked(clips: Array, i: int) -> bool:
	return i > 0 and i < clips.size() and String(clips[i].get("continues", "")) == String(clips[i - 1].id)


## Pedaços vizinhos de um corte no mesmo take: contínuos por construção.
static func _same_shot(prev: Dictionary, cur: Dictionary) -> bool:
	return prev.takeId == cur.takeId and absf(float(cur["in"]) - float(prev.out)) < Anim.SAME_TIME


## O que salta na passagem da cena i-1 para a i (vazio = emenda perfeita).
static func jumps(data: Dictionary, i: int) -> Array:
	var clips: Array = data.sequence.clips
	var prev: Dictionary = clips[i - 1]
	var cur: Dictionary = clips[i]
	if _same_shot(prev, cur):
		return []
	return diff(state(take_of(data, prev.takeId), prev, float(prev.out)), state(take_of(data, cur.takeId), cur, float(cur["in"])))


## Leva o fim de cada cena para o começo da que a continua. Se foi o começo dela que mudou desde a
## última emenda, alguém quis mudar: nada é escrito e a cena volta na lista de quebradas
## [{"index", "what"}], para quem chamou decidir (virar corte ou recusar a mudança).
static func sync(data: Dictionary) -> Array:
	var broken := []
	var clips: Array = data.get("sequence", {}).get("clips", [])
	for i in range(1, clips.size()):
		if not linked(clips, i):
			continue
		var prev: Dictionary = clips[i - 1]
		var cur: Dictionary = clips[i]
		if _same_shot(prev, cur):
			cur.erase("link")
			continue
		var take := take_of(data, cur.takeId)
		var want := state(take_of(data, prev.takeId), prev, float(prev.out))
		var have := state(take, {}, float(cur["in"]))   # inclui o que está escondido
		var edited: Array = diff(cur.link, have) if cur.has("link") else []
		if not edited.is_empty():
			broken.append({"index": i, "what": edited})
			continue
		if not diff(want, have).is_empty():
			_apply(want, take, float(cur["in"]), cur.get("hidden", []))
		cur.link = state(take, {}, float(cur["in"]))
	return broken


## Marca a cena i como continuação da anterior e ajusta o começo dela.
static func join(data: Dictionary, i: int) -> void:
	var clips: Array = data.sequence.clips
	clips[i].continues = clips[i - 1].id
	clips[i].erase("link")
	sync(data)


static func cut(clip: Dictionary) -> void:
	clip.continues = ""
	clip.erase("link")


## Projetos antigos não tinham a marca: emendas que já batem passam a ser acompanhadas.
static func adopt(data: Dictionary) -> void:
	var clips: Array = data.sequence.clips
	for i in range(1, clips.size()):
		if not clips[i].has("continues"):
			clips[i].continues = clips[i - 1].id if jumps(data, i).is_empty() else ""


static func _apply(want: Dictionary, take: Dictionary, t: float, hidden: Array) -> void:
	if want.sky != "":
		take.sky = want.sky
	else:
		take.erase("sky")
	var mine := {}
	for el in take.elements:
		mine[el.id] = el
	if mine.has(want.cam):
		take.activeCameraId = want.cam
	var tracks := {}
	for trk in take.tracks:
		tracks[trk.elementId] = trk["keys"]
	for id in want.els:
		if not mine.has(id) or (hidden.has(id) and mine[id].kind != "camera"):
			continue
		var el: Dictionary = mine[id]
		var w: Dictionary = want.els[id]
		if w.has("color") and w.color != "":
			el.color = w.color
		if w.has("light"):
			el.props = w.light.duplicate()
		var keys: Array = tracks.get(id, [])
		if keys.is_empty():
			el.pos = w.pos.duplicate()
			el.rot = w.rot.duplicate()
			if w.has("scale"):
				el.scale = w.scale.duplicate()
			if w.has("lens"):
				el.props = el.get("props", {})
				el.props.lens = w.lens
		else:
			var v := Anim.sample(el, keys, t)
			var key := {"t": snappedf(t, 0.01), "pos": w.pos.duplicate(), "rot": w.rot.duplicate(),
				"scale": w.scale.duplicate() if w.has("scale") else Anim.arr(v.scale)}
			if w.has("lens"):
				key.lens = w.lens
			Anim.set_key(keys, key)
