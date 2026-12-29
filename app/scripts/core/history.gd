class_name History
extends RefCounted
## Histórico de desfazer/refazer por fotos do projeto inteiro.
##
## Cada passo guarda uma cópia dos dados do projeto, um rótulo do que mudou em relação ao passo
## anterior e o contexto do editor (cena aberta e tempo), usado para voltar a um lugar válido
## quando a cena em que o usuário está deixa de existir depois de desfazer.
## Não conhece a interface: quem chama decide quando fechar um passo (ex.: ao soltar o dedo).

const MAX_STEPS := 60

var steps: Array = []    # {data: Dictionary, sig: int, label: Array[chave, argumento], ctx: Dictionary}
var index := -1


static func signature(data: Dictionary) -> int:
	return JSON.stringify(data).hash()


## Começa um histórico novo a partir do estado atual.
func reset(data: Dictionary, ctx: Dictionary = {}) -> void:
	steps = [{"data": data.duplicate(true), "sig": signature(data), "label": ["HIST_START", ""], "ctx": ctx}]
	index = 0


## Registra o estado atual se ele mudou desde o passo em que estamos. Devolve true se criou um passo.
## Uma mudança nova descarta o que estava para refazer.
func commit(data: Dictionary, ctx: Dictionary = {}, named: Array = []) -> bool:
	if index < 0:
		reset(data, ctx)
		return false
	var sig := signature(data)
	if steps[index].sig == sig:
		return false
	var label: Array = named if not named.is_empty() else describe(steps[index].data, data)
	steps.resize(index + 1)
	steps.append({"data": data.duplicate(true), "sig": sig, "label": label, "ctx": ctx})
	if steps.size() > MAX_STEPS:
		steps.pop_front()
	index = steps.size() - 1
	return true


func can_undo() -> bool:
	return index > 0


func can_redo() -> bool:
	return index >= 0 and index < steps.size() - 1


## Volta um passo. Devolve {"data", "ctx", "label"} (label = o que foi desfeito) ou {} se não há o que desfazer.
func undo() -> Dictionary:
	if not can_undo():
		return {}
	var undone: Array = steps[index].label
	index -= 1
	return _state(index, undone)


func redo() -> Dictionary:
	if not can_redo():
		return {}
	index += 1
	return _state(index, steps[index].label)


## Pula direto para o passo i (lista do histórico).
func go_to(i: int) -> Dictionary:
	if i < 0 or i >= steps.size() or i == index:
		return {}
	index = i
	return _state(index, steps[index].label)


func _state(i: int, label: Array) -> Dictionary:
	return {"data": steps[i].data.duplicate(true), "ctx": steps[i].ctx, "label": label}


## Rótulo do que mudou de `a` para `b`: [chave de tradução, argumento]. Olha do mais amplo
## (projeto, cenas do filme) para o mais específico (um elemento).
static func describe(a: Dictionary, b: Dictionary) -> Array:
	if a.get("id", "") != b.get("id", ""):
		return ["HIST_PROJECT", String(b.get("name", ""))]
	var ca: Array = a.get("sequence", {}).get("clips", [])
	var cb: Array = b.get("sequence", {}).get("clips", [])
	var ta := _takes(a)
	var tb := _takes(b)
	if cb.size() > ca.size():
		# cortar cria uma cena a mais sem criar take; cena nova cria os dois
		return ["HIST_SCENE_CUT" if tb.size() == ta.size() else "HIST_SCENE_ADD", ""]
	if cb.size() < ca.size():
		return ["HIST_SCENE_DEL", ""]
	for i in ca.size():
		if ca[i].get("id", "") != cb[i].get("id", ""):
			return ["HIST_SCENE_ORDER", ""]
	for i in ca.size():
		if ca[i] != cb[i]:
			if _without(ca[i], ["hidden"]) == _without(cb[i], ["hidden"]):
				var ha: Array = ca[i].get("hidden", [])
				var hb: Array = cb[i].get("hidden", [])
				var els := _by(tb.get(cb[i].get("takeId", ""), {}).get("elements", []), "id")
				for eid in hb + ha:
					if ha.has(eid) != hb.has(eid):
						return ["HIST_HIDE" if hb.has(eid) else "HIST_SHOW", String(els.get(eid, {}).get("title", ""))]
			return ["HIST_SCENE_NOTE" if _without(ca[i], ["note"]) == _without(cb[i], ["note"]) else "HIST_SCENE_TRIM", ""]
	for id in tb:
		if not ta.has(id):
			continue
		var x: Dictionary = ta[id]
		var y: Dictionary = tb[id]
		var ea := _by(x.get("elements", []), "id")
		var eb := _by(y.get("elements", []), "id")
		for eid in eb:
			if not ea.has(eid):
				return ["HIST_ADD", String(eb[eid].get("title", ""))]
		for eid in ea:
			if not eb.has(eid):
				return ["HIST_DEL", String(ea[eid].get("title", ""))]
		var ka := _by(x.get("tracks", []), "elementId")
		var kb := _by(y.get("tracks", []), "elementId")
		for eid in eb:
			var title := String(eb[eid].get("title", ""))
			var keys_a: Array = ka.get(eid, {}).get("keys", [])
			var keys_b: Array = kb.get(eid, {}).get("keys", [])
			if keys_a != keys_b:
				return ["HIST_NOTE" if _no_notes(keys_a) == _no_notes(keys_b) else "HIST_ANIM", title]
			if ea[eid] != eb[eid]:
				return ["HIST_EDIT", title]
		if x.get("activeCameraId", "") != y.get("activeCameraId", ""):
			return ["HIST_ACTIVE_CAM", String(eb.get(y.get("activeCameraId", ""), {}).get("title", ""))]
	# fichas dos elementos e regras do filme (textos para a IA)
	var sa: Dictionary = a.get("cast", {})
	var sb: Dictionary = b.get("cast", {})
	if sa != sb:
		for id in tb:
			for el in tb[id].get("elements", []):
				if sa.get(el.get("id", ""), {}) != sb.get(el.get("id", ""), {}):
					return ["HIST_NOTE", String(el.get("title", ""))]
		return ["HIST_NOTE", ""]
	if a.get("direction", {}) != b.get("direction", {}):
		return ["HIST_DIRECTION", ""]
	return ["HIST_CHANGE", ""]


static func _without(d: Dictionary, fields: Array) -> Dictionary:
	var out := d.duplicate()
	for f in fields:
		out.erase(f)
	return out


static func _no_notes(keys: Array) -> Array:
	var out := []
	for k in keys:
		out.append(_without(k, ["note"]))
	return out


static func _takes(data: Dictionary) -> Dictionary:
	var out := {}
	for s in data.get("scenes", []):
		for t in s.get("takes", []):
			out[t.get("id", "")] = t
	return out


static func _by(items: Array, key: String) -> Dictionary:
	var out := {}
	for it in items:
		out[it.get(key, "")] = it
	return out
