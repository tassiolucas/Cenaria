class_name Anim
extends RefCounted
## Keyframes de elementos (posição, rotação, escala, lente). Funções puras, sem nós.
## Uma chave: {"t": seg, "pos": [x,y,z], "rot": [x,y,z] em graus, "scale": [x,y,z], "lens": mm (só câmera),
##             "note": comentário do diretor sobre aquele instante (opcional)}

const SAME_TIME := 0.02


static func v3(a) -> Vector3:
	if a is Vector3:
		return a
	if a is Array and a.size() >= 3:
		return Vector3(a[0], a[1], a[2])
	return Vector3.ZERO


static func arr(v: Vector3) -> Array:
	return [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001), snappedf(v.z, 0.0001)]


## Valores do elemento no tempo t. Sem chaves, devolve os valores base do elemento.
static func sample(element: Dictionary, keys: Array, t: float) -> Dictionary:
	var base := {
		"pos": v3(element.get("pos", [0, 0, 0])),
		"rot": v3(element.get("rot", [0, 0, 0])),
		"scale": v3(element.get("scale", [1, 1, 1])),
		"lens": float(element.get("props", {}).get("lens", 35.0)),
	}
	if keys.is_empty():
		return base
	if keys.size() == 1 or t <= float(keys[0].t):
		return _key_values(keys[0], base)
	if t >= float(keys[-1].t):
		return _key_values(keys[-1], base)
	var i := 0
	while i < keys.size() - 2 and t > float(keys[i + 1].t):
		i += 1
	var k1: Dictionary = keys[i]
	var k2: Dictionary = keys[i + 1]
	var u: float = (t - float(k1.t)) / max(float(k2.t) - float(k1.t), 0.0001)
	var a := _key_values(k1, base)
	var b := _key_values(k2, base)
	var p0: Vector3 = _key_values(keys[max(i - 1, 0)], base).pos
	var p3: Vector3 = _key_values(keys[min(i + 2, keys.size() - 1)], base).pos
	var q1 := Quaternion.from_euler(a.rot * PI / 180.0)
	var q2 := Quaternion.from_euler(b.rot * PI / 180.0)
	return {
		# Catmull-Rom: o caminho passa por todas as chaves, sem quinas
		"pos": a.pos.cubic_interpolate(b.pos, p0, p3, u),
		"rot": q1.slerp(q2, u).get_euler() * 180.0 / PI,
		"scale": a.scale.lerp(b.scale, u),
		"lens": lerpf(a.lens, b.lens, u),
	}


static func _key_values(k: Dictionary, base: Dictionary) -> Dictionary:
	return {
		"pos": v3(k.get("pos", arr(base.pos))),
		"rot": v3(k.get("rot", arr(base.rot))),
		"scale": v3(k.get("scale", arr(base.scale))),
		"lens": float(k.get("lens", base.lens)),
	}


## Insere ou substitui a chave no tempo t, mantendo a lista ordenada.
## O comentário da chave antiga continua nela: mexer no objeto não apaga o que foi escrito.
static func set_key(keys: Array, key: Dictionary) -> void:
	for i in keys.size():
		if abs(float(keys[i].t) - float(key.t)) < SAME_TIME:
			if not key.has("note") and String(keys[i].get("note", "")) != "":
				key.note = keys[i].note
			keys[i] = key
			return
	keys.append(key)
	keys.sort_custom(func(a, b): return float(a.t) < float(b.t))


static func remove_key(keys: Array, t: float) -> bool:
	for i in keys.size():
		if abs(float(keys[i].t) - t) < SAME_TIME:
			keys.remove_at(i)
			return true
	return false


static func key_at(keys: Array, t: float) -> int:
	for i in keys.size():
		if abs(float(keys[i].t) - t) < SAME_TIME:
			return i
	return -1


## Novo tempo de `t` quando o trecho [a, b] de um take passa a terminar em `nb` (a cena encurta
## ou estica e os keyframes acompanham): antes de `a` nada muda, dentro do trecho o tempo é
## comprimido ou esticado na mesma proporção, e o que vem depois de `b` só desloca.
static func retime(t: float, a: float, b: float, nb: float) -> float:
	if t <= a:
		return t
	if t <= b + 0.0001:
		return a + (t - a) * (nb - a) / max(b - a, 0.0001)
	return t + (nb - b)
