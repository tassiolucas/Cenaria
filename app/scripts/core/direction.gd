class_name Direction
extends RefCounted
## Roteiro de direção: tudo o que a cena 3D sabe sobre o filme, em dados e em texto, para guiar
## uma IA de vídeo. Junta o que o diretor escreveu (regras do filme, ficha de cada elemento,
## descrição de cada cena e comentário de cada keyframe) com o que o app calcula (tempos e quadros
## exatos, movimento da câmera, o que entra e sai de quadro, tamanho e posição de cada coisa).
## Funções puras, sem nós: quem chama entrega a caixa local de cada elemento.

const FORMAT := "cenaria-direction"
const VERSION := 1
const STEP := 0.1           # passo da análise, em segundos
const SAMPLE_EVERY := 0.5   # passo das amostras gravadas no JSON
const SEEN := ["object", "character"]   # o que aparece no filme (câmeras e luzes não)
const UNIT_BOX := AABB(Vector3(-0.5, 0, -0.5), Vector3(1, 1, 1))


# ---------------------------------------------------------------- dados

## project: dados do projeto. scenes: [{clip, take, start, boxes: {id do elemento: AABB local}}],
## na ordem do filme. video: {file, fps, frames, width, height, aspect}.
static func build(project: Dictionary, scenes: Array, video: Dictionary) -> Dictionary:
	# o que está escondido numa cena não existe para a IA naquela cena
	scenes = scenes.map(func(sc): return sc.merged({"take": visible_take(sc.take, sc.clip)}, true))
	var fps: int = max(int(video.get("fps", 30)), 1)
	var width: int = int(video.get("width", 1920))
	var height: int = max(int(video.get("height", 1080)), 1)
	var ratio: float = float(width) / height
	var total := 0.0
	for sc in scenes:
		total = max(total, float(sc.start) + float(sc.clip.out) - float(sc.clip["in"]))
	var frames: int = int(video.get("frames", int(ceil(total * fps))))
	var rules: Dictionary = project.get("direction", {})
	var doc := {
		"format": FORMAT,
		"version": VERSION,
		"conventions": {
			"units": "meters, seconds, degrees",
			"world": "right-handed, Y up; a camera looks along its own -Z",
			"screen": "x 0 = left edge, 1 = right edge; y 0 = top, 1 = bottom; box = [x, y, width, height]",
			"height": "element height on screen as a fraction of the frame height, before clipping at the frame edges",
			"time": "t = seconds from the start of the video; frame = round(t * fps)",
		},
		"project": {
			"name": String(project.get("name", "")),
			"style": String(rules.get("style", "")).strip_edges(),
			"never": to_list(rules.get("never", "")),
		},
		"video": {"file": String(video.get("file", "")), "fps": fps, "frames": frames, "duration": _r(total, 3),
			"width": width, "height": height, "aspect": String(video.get("aspect", ""))},
		"cast": _cast(project, scenes),
		"scenes": [],
	}
	for i in scenes.size():
		doc.scenes.append(_scene(scenes[i], i, fps, frames, ratio))
		doc.scenes[i].continues_previous = i > 0 and _continues(scenes[i - 1], scenes[i])
	doc.camera_track = _camera_track(scenes, fps, frames)
	var never: Array = doc.project.never.duplicate()
	for c in doc.cast:
		for n in c.never:
			if not never.has(n):
				never.append(n)
	doc.never_all = never
	return doc


## A cena segue a anterior sem corte? (marcada como continuação, ou pedaço seguinte do mesmo take)
static func _continues(prev: Dictionary, cur: Dictionary) -> bool:
	if String(cur.clip.get("continues", "")) != String(prev.clip.get("id", "-")):
		return false
	if prev.take.id == cur.take.id and absf(float(cur.clip["in"]) - float(prev.clip.out)) < Anim.SAME_TIME:
		return true
	return Continuity.diff(Continuity.state(prev.take, prev.clip, float(prev.clip.out)),
		Continuity.state(cur.take, cur.clip, float(cur.clip["in"]))).is_empty()


## O take sem os elementos escondidos nesta cena (clip.hidden). Não altera o original.
static func visible_take(take: Dictionary, clip: Dictionary) -> Dictionary:
	var hidden: Array = clip.get("hidden", [])
	if hidden.is_empty():
		return take
	var out := take.duplicate()
	out.elements = take.get("elements", []).filter(func(e): return e.get("kind", "") == "camera" or not hidden.has(e.id))
	return out


## Texto livre em lista: um item por linha ou separado por ponto e vírgula.
static func to_list(text) -> Array:
	var out := []
	for line in String(text).replace(";", "\n").split("\n"):
		var s := line.strip_edges()
		if s != "" and not out.has(s):
			out.append(s)
	return out


static func note_of(d: Dictionary) -> String:
	return String(d.get("note", "")).strip_edges()


## Elenco: cada coisa que aparece no filme, uma vez, com a ficha escrita pelo diretor.
static func _cast(project: Dictionary, scenes: Array) -> Array:
	var sheets: Dictionary = project.get("cast", {})
	var by_title := {}
	var out := []
	for sc in scenes:
		var animated := {}
		for trk in sc.take.get("tracks", []):
			if not trk.get("keys", []).is_empty():
				animated[trk.elementId] = true
		for el in sc.take.get("elements", []):
			if not el.get("kind", "") in SEEN:
				continue
			var title := String(el.get("title", ""))
			if not by_title.has(title):
				by_title[title] = {"title": title, "kind": el.kind, "desc": "", "never": [], "animated": false, "ids": []}
				out.append(by_title[title])
			var entry: Dictionary = by_title[title]
			if not entry.ids.has(el.id):
				entry.ids.append(el.id)
				var sheet: Dictionary = sheets.get(el.id, {})
				if entry.desc == "":
					entry.desc = String(sheet.get("desc", "")).strip_edges()
				for n in to_list(sheet.get("never", "")):
					if not entry.never.has(n):
						entry.never.append(n)
			if animated.has(el.id):
				entry.animated = true
	return out


static func _keys_by_element(take: Dictionary) -> Dictionary:
	var keys := {}
	for trk in take.get("tracks", []):
		keys[trk.elementId] = trk.get("keys", [])
	return keys


static func active_camera(take: Dictionary) -> Dictionary:
	var first := {}
	for el in take.get("elements", []):
		if el.get("kind", "") != "camera":
			continue
		if el.id == take.get("activeCameraId", ""):
			return el
		if first.is_empty():
			first = el
	return first


static func _frame(t: float, fps: int, frames: int) -> int:
	return clampi(int(round(t * fps)), 0, max(frames - 1, 0))


static func _scene(sc: Dictionary, index: int, fps: int, frames: int, ratio: float) -> Dictionary:
	var clip: Dictionary = sc.clip
	var take: Dictionary = sc.take
	var boxes: Dictionary = sc.get("boxes", {})
	var t_in := float(clip["in"])
	var t_out := float(clip.out)
	var start := float(sc.start)
	var end := start + t_out - t_in
	var keys := _keys_by_element(take)
	var cam_el := active_camera(take)
	var out := {
		"index": index + 1, "start": _r(start, 3), "end": _r(end, 3), "fps": fps,
		"frames": [_frame(start, fps, frames), clampi(int(round(end * fps)) - 1, 0, max(frames - 1, 0))],
		"take_time": [_r(t_in, 3), _r(t_out, 3)],
		"note": note_of(clip), "camera": {}, "elements": [], "events": [], "beats": [], "samples": [], "stills": [],
	}
	# tempos da análise, do começo ao fim da cena
	var n: int = max(int(round((t_out - t_in) / STEP)), 1)
	var times := []
	for i in n + 1:
		times.append(lerpf(t_in, t_out, float(i) / n))
	var cams := []
	if not cam_el.is_empty():
		for t in times:
			cams.append(_camera_at(cam_el, keys.get(cam_el.id, []), t))
		out.camera = {
			"title": String(cam_el.get("title", "")),
			"lens_mm": [_r(cams[0].lens, 1), _r(cams[-1].lens, 1)],
			"height_m": [_r(cams[0].xf.origin.y, 2), _r(cams[-1].xf.origin.y, 2)],
			"moves": [],
		}
		for seg in _segments(keys.get(cam_el.id, []), t_in, t_out):
			var mv := _camera_move(cam_el, keys.get(cam_el.id, []), seg[0], seg[1])
			mv["from"] = _r(start + seg[0] - t_in, 3)
			mv["to"] = _r(start + seg[1] - t_in, 3)
			out.camera.moves.append(mv)
	# cada elemento: onde aparece, quando entra e sai, como se move
	var seen := {}   # id → [projeção em cada tempo]
	for el in take.get("elements", []):
		if not el.get("kind", "") in SEEN:
			continue
		var ekeys: Array = keys.get(el.id, [])
		var box: AABB = boxes.get(el.id, UNIT_BOX)
		var entry := {"id": el.id, "title": String(el.get("title", "")), "kind": el.kind,
			"in_frame": [], "always": false, "never_in_frame": cams.is_empty(), "enters": [], "exits": [], "moves": []}
		if not cams.is_empty():
			var track := []
			for i in times.size():
				var v := Anim.sample(el, ekeys, times[i])
				var xf := Framing.xform(v.pos, v.rot, v.scale)
				var pr := Framing.project(cams[i].xf, cams[i].fov, ratio, Framing.corners(xf, box))
				if el.kind == "character":
					pr.facing = Framing.facing(cams[i].xf, xf)
				track.append(pr)
			seen[el.id] = track
			_visibility(entry, track, times, t_in, start, fps, frames)
		for seg in _segments(ekeys, t_in, t_out):
			var mv := _element_move(el, ekeys, box, seg[0], seg[1], cam_el, keys.get(cam_el.get("id", ""), []), ratio)
			if mv.still:
				continue
			mv["from"] = _r(start + seg[0] - t_in, 3)
			mv["to"] = _r(start + seg[1] - t_in, 3)
			entry.moves.append(mv)
		out.elements.append(entry)
	# comentários dos keyframes que caem dentro da cena
	for el in take.get("elements", []):
		for k in keys.get(el.id, []):
			var kt := float(k.t)
			if note_of(k) == "" or kt < t_in - 0.011 or kt > t_out + 0.011:
				continue
			var ft := start + clampf(kt, t_in, t_out) - t_in
			var ev := {"t": _r(ft, 3), "frame": _frame(ft, fps, frames), "who": String(el.get("title", "")), "kind": el.kind, "note": note_of(k)}
			if seen.has(el.id):
				var i: int = clampi(int(round((kt - t_in) / max(t_out - t_in, 0.0001) * n)), 0, n)
				ev.framing = _item(String(el.get("title", "")), el.kind, seen[el.id][i])
			out.events.append(ev)
	out.events.sort_custom(func(a, b): return float(a.t) < float(b.t))
	# trechos entre um comentário e o próximo: o que vale em cada pedaço da cena
	var cuts := [start]
	for ev in out.events:
		if float(ev.t) > float(cuts[-1]) + 0.011 and float(ev.t) < end - 0.011:
			cuts.append(float(ev.t))
	cuts.append(end)
	for i in cuts.size() - 1:
		var notes := []
		for ev in out.events:
			var at_start: bool = abs(float(ev.t) - float(cuts[i])) < 0.011
			if at_start or (i == cuts.size() - 2 and float(ev.t) >= end - 0.011):
				notes.append("%s: %s" % [ev.who, ev.note])
		out.beats.append({"from": _r(cuts[i], 3), "to": _r(cuts[i + 1], 3),
			"frames": [_frame(cuts[i], fps, frames), clampi(int(round(float(cuts[i + 1]) * fps)) - 1, 0, max(frames - 1, 0))], "notes": notes})
	# amostras: o enquadramento de tudo o que está à vista, a cada meio segundo
	if not cams.is_empty():
		var every: int = max(int(round(SAMPLE_EVERY / max((t_out - t_in) / n, 0.0001))), 1)
		for i in times.size():
			if i % every != 0 and i != times.size() - 1:
				continue
			var ft: float = start + times[i] - t_in
			var items := []
			for el in take.get("elements", []):
				if seen.has(el.id) and seen[el.id][i].visible:
					items.append(_item(String(el.get("title", "")), el.kind, seen[el.id][i]))
			items.sort_custom(func(a, b): return float(a.height) > float(b.height))
			out.samples.append({"t": _r(ft, 3), "frame": _frame(ft, fps, frames), "lens_mm": _r(cams[i].lens, 1), "items": items})
	return out


static func _camera_at(cam_el: Dictionary, ckeys: Array, t: float) -> Dictionary:
	var v := Anim.sample(cam_el, ckeys, t)
	return {"xf": Framing.xform(v.pos, v.rot), "fov": Framing.fov_for_lens(v.lens), "lens": float(v.lens)}


## Pedaços da cena entre um keyframe e o próximo: [[a, b], ...] em tempo do take.
static func _segments(ekeys: Array, t_in: float, t_out: float) -> Array:
	var cuts := [t_in]
	for k in ekeys:
		var t := float(k.t)
		if t > float(cuts[-1]) + 0.011 and t < t_out - 0.011:
			cuts.append(t)
	cuts.append(t_out)
	var out := []
	for i in cuts.size() - 1:
		out.append([cuts[i], cuts[i + 1]])
	return out


## Um elemento num instante, pronto para o JSON.
static func _item(title: String, kind: String, pr: Dictionary) -> Dictionary:
	var box: Rect2 = pr.box
	var raw: Rect2 = pr.raw
	var it := {"el": title, "kind": kind, "visible": pr.visible,
		"box": [_r(box.position.x, 3), _r(box.position.y, 3), _r(box.size.x, 3), _r(box.size.y, 3)],
		"center": [_r(box.get_center().x, 3), _r(box.get_center().y, 3)],
		"height": _r(min(raw.size.y, 99.0), 3), "width": _r(min(raw.size.x, 99.0), 3),
		"inside": _r(pr.inside, 2), "cut": pr.cut, "distance_m": _r(pr.distance, 2)}
	if pr.has("facing"):
		it.facing = pr.facing
		it.shot = Framing.shot(raw.size.y)
	return it


## Preenche em que trechos o elemento está em quadro e por onde entra e sai.
static func _visibility(entry: Dictionary, track: Array, times: Array, t_in: float, start: float, fps: int, frames: int) -> void:
	var run := -1
	for i in track.size() + 1:
		var vis: bool = i < track.size() and track[i].visible
		if vis and run < 0:
			run = i
			if i > 0:
				var ft: float = start + times[i] - t_in
				entry.enters.append({"t": _r(ft, 3), "frame": _frame(ft, fps, frames), "side": Framing.nearest_edge(track[i].box.get_center())})
		elif not vis and run >= 0:
			entry.in_frame.append([_r(start + times[run] - t_in, 3), _r(start + times[i - 1] - t_in, 3)])
			if i < track.size():
				var ft: float = start + times[i] - t_in
				entry.exits.append({"t": _r(ft, 3), "frame": _frame(ft, fps, frames), "side": Framing.nearest_edge(track[i - 1].box.get_center())})
			run = -1
	entry.never_in_frame = entry.in_frame.is_empty()
	entry.always = entry.in_frame.size() == 1 and entry.enters.is_empty() and entry.exits.is_empty()


## O que a câmera faz entre dois instantes, como num set: para frente e para o lado no chão
## (na direção em que ela aponta no começo do trecho) e para cima e para baixo na vertical do mundo.
static func _camera_move(cam_el: Dictionary, ckeys: Array, a: float, b: float) -> Dictionary:
	var va := Anim.sample(cam_el, ckeys, a)
	var vb := Anim.sample(cam_el, ckeys, b)
	var sa := Framing.xform(va.pos, va.rot)
	var sb := Framing.xform(vb.pos, vb.rot)
	var step: Vector3 = sb.origin - sa.origin
	var ahead := Vector3(-sa.basis.z.x, 0.0, -sa.basis.z.z)
	if ahead.length() < 0.05:
		ahead = Vector3(sa.basis.y.x, 0.0, sa.basis.y.z)   # câmera olhando reto para baixo ou para cima
	ahead = ahead.normalized()
	var side := Vector3(sa.basis.x.x, 0.0, sa.basis.x.z).normalized()
	var d := Vector3(step.dot(side), step.y, -step.dot(ahead))
	var e: Vector3 = (sa.basis.inverse() * sb.basis).get_euler() * 180.0 / PI
	var mv := {"forward_m": _r(-d.z, 2), "right_m": _r(d.x, 2), "up_m": _r(d.y, 2),
		"pan_left_deg": _r(e.y, 1), "tilt_up_deg": _r(e.x, 1), "roll_deg": _r(e.z, 1),
		"lens_mm": [_r(va.lens, 1), _r(vb.lens, 1)], "types": []}
	if abs(d.z) >= 0.1:
		mv.types.append("dolly_in" if d.z < 0.0 else "dolly_out")
	if abs(d.x) >= 0.1:
		mv.types.append("truck_right" if d.x > 0.0 else "truck_left")
	if abs(d.y) >= 0.1:
		mv.types.append("pedestal_up" if d.y > 0.0 else "pedestal_down")
	if abs(e.y) >= 2.0:
		mv.types.append("pan_left" if e.y > 0.0 else "pan_right")
	if abs(e.x) >= 2.0:
		mv.types.append("tilt_up" if e.x > 0.0 else "tilt_down")
	if abs(e.z) >= 2.0:
		mv.types.append("roll")
	if abs(float(vb.lens) - float(va.lens)) >= 1.0:
		mv.types.append("zoom_in" if vb.lens > va.lens else "zoom_out")
	if mv.types.is_empty():
		mv.types.append("static")
	return mv


## O que um elemento faz entre dois instantes: quanto anda, para onde na tela, se gira ou muda de tamanho.
static func _element_move(el: Dictionary, ekeys: Array, box: AABB, a: float, b: float, cam_el: Dictionary, ckeys: Array, ratio: float) -> Dictionary:
	var va := Anim.sample(el, ekeys, a)
	var vb := Anim.sample(el, ekeys, b)
	var d: Vector3 = vb.pos - va.pos
	var xa := Framing.xform(va.pos, va.rot, va.scale)
	var xb := Framing.xform(vb.pos, vb.rot, vb.scale)
	var e: Vector3 = (Basis.from_euler(va.rot * PI / 180.0).inverse() * Basis.from_euler(vb.rot * PI / 180.0)).get_euler() * 180.0 / PI
	var sa: float = max(va.scale.x, max(va.scale.y, va.scale.z))
	var sb: float = max(vb.scale.x, max(vb.scale.y, vb.scale.z))
	var mv := {"distance_m": _r(d.length(), 2), "up_m": _r(d.y, 2), "seconds": _r(b - a, 2),
		"speed_m_s": _r(d.length() / max(b - a, 0.0001), 2),
		"turn_left_deg": _r(e.y, 1), "tilt_deg": _r(max(abs(e.x), abs(e.z)), 1), "scale": [_r(sa, 2), _r(sb, 2)],
		"still": d.length() < 0.03 and abs(e.y) < 1.5 and abs(e.x) < 1.5 and abs(e.z) < 1.5 and abs(sb - sa) < 0.02}
	if not cam_el.is_empty():
		var ca := _camera_at(cam_el, ckeys, a)
		var cb := _camera_at(cam_el, ckeys, b)
		mv.closer_m = _r(ca.xf.origin.distance_to(xa * box.get_center()) - cb.xf.origin.distance_to(xb * box.get_center()), 2)
		var pa := Framing.project(ca.xf, ca.fov, ratio, Framing.corners(xa, box))
		var pb := Framing.project(cb.xf, cb.fov, ratio, Framing.corners(xb, box))
		if pa.visible and pb.visible:
			mv.screen = [Framing.thirds(pa.box.get_center()), Framing.thirds(pb.box.get_center())]
	return mv


## A câmera que grava em cada quadro do vídeo: [x, y, z, qx, qy, qz, qw, campo de visão horizontal].
static func _camera_track(scenes: Array, fps: int, frames: int) -> Dictionary:
	var rows := []
	var rigs := []   # por cena: a câmera que grava e os keyframes dela
	for sc in scenes:
		var cam_of := active_camera(sc.take)
		rigs.append([cam_of, _keys_by_element(sc.take).get(cam_of.get("id", ""), [])])
	for f in frames:
		var ft := float(f) / fps
		var row := []
		for i in scenes.size():
			var sc: Dictionary = scenes[i]
			var len := float(sc.clip.out) - float(sc.clip["in"])
			var last: bool = i == scenes.size() - 1
			if ft < float(sc.start) + len - 0.00001 or last:
				var cam_el: Dictionary = rigs[i][0]
				if not cam_el.is_empty():
					var t: float = clamp(float(sc.clip["in"]) + ft - float(sc.start), float(sc.clip["in"]), float(sc.clip.out))
					var c := _camera_at(cam_el, rigs[i][1], t)
					var q: Quaternion = c.xf.basis.get_rotation_quaternion()
					row = [_r(c.xf.origin.x, 4), _r(c.xf.origin.y, 4), _r(c.xf.origin.z, 4), _r(q.x, 5), _r(q.y, 5), _r(q.z, 5), _r(q.w, 5), _r(c.fov, 3)]
				break
		rows.append(row)
	return {"fps": fps, "columns": ["x", "y", "z", "qx", "qy", "qz", "qw", "fov_h_deg"], "frames": rows}


## A trilha da câmera no formato dos conjuntos RealEstate10K, usado por modelos com controle de
## câmera: por quadro, tempo em microssegundos, fx fy cx cy (em fração da largura e da altura),
## dois zeros e a matriz 3x4 do mundo para a câmera, na convenção OpenCV (x direita, y baixo, z frente).
static func camera_re10k(doc: Dictionary) -> String:
	var fps: int = doc.video.fps
	var ratio: float = float(doc.video.width) / max(float(doc.video.height), 1.0)
	var lines := PackedStringArray(["cenaria://%s" % doc.video.file])
	var rows: Array = doc.camera_track.frames
	for f in rows.size():
		var r: Array = rows[f]
		if r.size() < 8:
			continue
		var c2w := Transform3D(Basis(Quaternion(r[3], r[4], r[5], r[6])), Vector3(r[0], r[1], r[2]))
		var cv := Basis(c2w.basis.x, -c2w.basis.y, -c2w.basis.z)   # eixos da câmera na convenção OpenCV, no mundo
		var rot := cv.transposed()                                   # mundo → câmera
		var t: Vector3 = -(rot * c2w.origin)
		var fx: float = 0.5 / tan(deg_to_rad(float(r[7])) * 0.5)
		var nums := [int(round(f * 1000000.0 / fps)), fx, fx * ratio, 0.5, 0.5, 0.0, 0.0,
			rot.x.x, rot.y.x, rot.z.x, t.x, rot.x.y, rot.y.y, rot.z.y, t.y, rot.x.z, rot.y.z, rot.z.z, t.z]
		var parts := PackedStringArray()
		for i in nums.size():
			parts.append(str(nums[i]) if i == 0 else "%.6f" % nums[i])
		lines.append(" ".join(parts))
	return "\n".join(lines) + "\n"


static func _r(x: float, digits: int) -> float:
	return snappedf(x, pow(10.0, -digits))


## JSON legível: abre os níveis de cima em linhas e deixa compactas as listas de números e o que
## está mais fundo (uma amostra, um quadro da câmera ou um keyframe por linha).
static func to_json(v, depth := 0, max_depth := 4) -> String:
	if not (v is Dictionary or v is Array) or v.is_empty() or depth >= max_depth:
		return JSON.stringify(v)
	if v is Array and v.all(func(x): return not (x is Dictionary or x is Array)):
		return JSON.stringify(v)
	var pad := " ".repeat(depth + 1)
	var parts := PackedStringArray()
	if v is Dictionary:
		for k in v:
			parts.append("%s%s: %s" % [pad, JSON.stringify(String(k)), to_json(v[k], depth + 1, max_depth)])
		return "{\n" + ",\n".join(parts) + "\n" + " ".repeat(depth) + "}"
	for x in v:
		parts.append(pad + to_json(x, depth + 1, max_depth))
	return "[\n" + ",\n".join(parts) + "\n" + " ".repeat(depth) + "]"


# ---------------------------------------------------------------- texto

static func _t(key: String) -> String:
	return String(TranslationServer.translate(key))


static func timecode(t: float) -> String:
	var m := int(t / 60.0)
	return "%d:%04.1f" % [m, t - m * 60.0]


static func _num(x: float, digits := 1) -> String:
	return ("%." + str(digits) + "f") % x


## O roteiro em texto (Markdown), para ler ou colar numa IA.
static func markdown(doc: Dictionary) -> String:
	var v: Dictionary = doc.video
	var L := PackedStringArray()
	L.append("# " + _t("DIR_TITLE") % doc.project.name)
	L.append("")
	L.append(_t("DIR_VIDEO") % [v.file, _num(v.duration), v.fps, v.frames, v.width, v.height, v.aspect])
	L.append("")
	L.append("## " + _t("DIR_HOWTO_TITLE"))
	L.append("")
	for i in 8:
		L.append("%d. %s" % [i + 1, _t("DIR_HOWTO_%d" % (i + 1))])
	L.append("")
	L.append("## " + _t("DIR_STYLE_TITLE"))
	L.append("")
	L.append(doc.project.style if doc.project.style != "" else _t("DIR_EMPTY"))
	if not doc.project.never.is_empty():
		L.append("")
		L.append("**%s:** %s" % [_t("DIR_NEVER"), "; ".join(PackedStringArray(doc.project.never))])
	L.append("")
	L.append("## " + _t("DIR_CAST_TITLE"))
	L.append("")
	L.append(_t("DIR_CAST_INTRO"))
	L.append("")
	for c in doc.cast:
		var desc: String = c.desc if c.desc != "" else _t("DIR_NO_DESC")
		if not desc.right(1) in [".", "!", "?", ")"]:
			desc += "."
		var line := "- **%s** (%s, %s): %s" % [c.title, _t("DIR_KIND_" + c.kind), _t("DIR_ANIMATED" if c.animated else "DIR_FIXED"), desc]
		if not c.never.is_empty():
			line += " **%s:** %s." % [_t("DIR_NEVER"), "; ".join(PackedStringArray(c.never))]
		if c.has("mask_color"):
			line += " " + _t("DIR_MASK_COLOR") % c.mask_color
		L.append(line)
	for sc in doc.scenes:
		L.append("")
		L.append("## " + _t("DIR_SCENE_TITLE") % [sc.index, timecode(sc.start), timecode(sc.end), sc.frames[0], sc.frames[1]])
		L.append("")
		L.append("**%s:** %s" % [_t("DIR_WHAT"), sc.note if sc.note != "" else _t("DIR_EMPTY")])
		L.append("")
		if sc.continues_previous:
			L.append(_t("DIR_CONTINUES") % [sc.index - 1, sc.index - 1])
			L.append("")
		_md_camera(L, sc)
		_md_frame(L, sc)
		_md_moves(L, sc)
		_md_timeline(L, sc)
	var stills := []
	for sc in doc.scenes:
		stills.append_array(sc.stills)
	if not stills.is_empty():
		L.append("")
		L.append("## " + _t("DIR_STILLS_TITLE"))
		L.append("")
		L.append(_t("DIR_STILLS_INTRO"))
		L.append("")
		for s in stills:
			L.append("- %s (%s %d): `%s`, %s" % [timecode(s.t), _t("DIR_FRAME_ABBR"), s.frame, s.file, s.why])
	if doc.has("files"):
		L.append("")
		L.append("## " + _t("DIR_FILES_TITLE"))
		L.append("")
		for f in doc.files:
			var what := _t("DIR_FILE_" + f.what)
			if f.what == "depth":
				what = what % [_num(doc.passes.depth.near_m, 2), _num(doc.passes.depth.far_m, 1)]
			L.append("- `%s`: %s" % [f.file, what])
	if not doc.never_all.is_empty():
		L.append("")
		L.append("## " + _t("DIR_NEGATIVE_TITLE"))
		L.append("")
		L.append("; ".join(PackedStringArray(doc.never_all)))
	return "\n".join(L) + "\n"


static func _md_camera(L: PackedStringArray, sc: Dictionary) -> void:
	var cam: Dictionary = sc.camera
	if cam.is_empty():
		L.append("**%s:** %s" % [_t("DIR_CAMERA"), _t("DIR_NO_CAMERA")])
		L.append("")
		return
	L.append("**%s** (%s, %s, %s):" % [_t("DIR_CAMERA"), cam.title, _t("DIR_LENS") % _num(cam.lens_mm[0], 0), _t("DIR_CAM_HEIGHT") % _num(cam.height_m[0], 2)])
	L.append("")
	for mv in cam.moves:
		L.append("- %s %s %s: %s" % [timecode(mv.from), _t("DIR_TO"), timecode(mv.to), camera_move_text(mv)])
	L.append("")


static func camera_move_text(mv: Dictionary) -> String:
	if mv.types == ["static"]:
		return _t("DIR_CAM_STATIC")
	var parts := PackedStringArray()
	for ty in mv.types:
		match ty:
			"dolly_in": parts.append(_t("DIR_CAM_FORWARD") % _num(abs(mv.forward_m)))
			"dolly_out": parts.append(_t("DIR_CAM_BACK") % _num(abs(mv.forward_m)))
			"truck_right": parts.append(_t("DIR_CAM_RIGHT") % _num(abs(mv.right_m)))
			"truck_left": parts.append(_t("DIR_CAM_LEFT") % _num(abs(mv.right_m)))
			"pedestal_up": parts.append(_t("DIR_CAM_UP") % _num(abs(mv.up_m)))
			"pedestal_down": parts.append(_t("DIR_CAM_DOWN") % _num(abs(mv.up_m)))
			"pan_left": parts.append(_t("DIR_CAM_PAN_L") % _num(abs(mv.pan_left_deg), 0))
			"pan_right": parts.append(_t("DIR_CAM_PAN_R") % _num(abs(mv.pan_left_deg), 0))
			"tilt_up": parts.append(_t("DIR_CAM_TILT_U") % _num(abs(mv.tilt_up_deg), 0))
			"tilt_down": parts.append(_t("DIR_CAM_TILT_D") % _num(abs(mv.tilt_up_deg), 0))
			"roll": parts.append(_t("DIR_CAM_ROLL") % _num(abs(mv.roll_deg), 0))
			"zoom_in", "zoom_out": parts.append(_t("DIR_CAM_ZOOM") % [_num(mv.lens_mm[0], 0), _num(mv.lens_mm[1], 0)])
	return ", ".join(parts)


## Em quadro e fora de quadro, com os instantes de entrada e de saída.
static func _md_frame(L: PackedStringArray, sc: Dictionary) -> void:
	if sc.camera.is_empty():
		return
	var out_names := PackedStringArray()
	L.append("**%s:**" % _t("DIR_IN_FRAME"))
	L.append("")
	for e in sc.elements:
		if e.never_in_frame:
			out_names.append(e.title)
			continue
		if e.always:
			L.append("- %s: %s" % [e.title, _t("DIR_ALWAYS")])
			continue
		var spans := PackedStringArray()
		for s in e.in_frame:
			spans.append("%s %s %s" % [timecode(s[0]), _t("DIR_TO"), timecode(s[1])])
		var extra := PackedStringArray()
		for x in e.enters:
			extra.append("%s %s" % [timecode(x.t), _t("DIR_ENTERS") % _t("DIR_VIA_" + x.side)])
		for x in e.exits:
			extra.append("%s %s" % [timecode(x.t), _t("DIR_EXITS") % _t("DIR_VIA_" + x.side)])
		L.append("- %s: %s (%s)" % [e.title, ", ".join(spans), "; ".join(extra)])
	L.append("")
	if not out_names.is_empty():
		L.append("**%s:** %s" % [_t("DIR_OUT_FRAME"), ", ".join(out_names)])
		L.append("")


static func _md_moves(L: PackedStringArray, sc: Dictionary) -> void:
	var rows := PackedStringArray()
	for e in sc.elements:
		for mv in e.moves:
			rows.append("- %s, %s %s %s: %s" % [e.title, timecode(mv.from), _t("DIR_TO"), timecode(mv.to), element_move_text(mv)])
	if rows.is_empty():
		return
	L.append("**%s:**" % _t("DIR_MOVES"))
	L.append("")
	L.append_array(rows)
	L.append("")


static func element_move_text(mv: Dictionary) -> String:
	var parts := PackedStringArray()
	if mv.distance_m >= 0.03:
		parts.append(_t("DIR_MOVE") % [_num(mv.distance_m), _num(mv.seconds), _num(mv.speed_m_s)])
		if abs(mv.up_m) >= 0.05:
			parts.append(_t("DIR_MOVE_UP" if mv.up_m > 0.0 else "DIR_MOVE_DOWN") % _num(abs(mv.up_m)))
		if mv.has("closer_m") and abs(mv.closer_m) >= 0.3:
			parts.append(_t("DIR_MOVE_NEAR" if mv.closer_m > 0.0 else "DIR_MOVE_FAR") % _num(abs(mv.closer_m)))
		if mv.has("screen") and mv.screen[0] != mv.screen[1]:
			parts.append(_t("DIR_MOVE_SCREEN") % [_place(mv.screen[0]), _place(mv.screen[1])])
	if abs(mv.turn_left_deg) >= 1.5:
		parts.append(_t("DIR_TURN_L" if mv.turn_left_deg > 0.0 else "DIR_TURN_R") % _num(abs(mv.turn_left_deg), 0))
	if mv.tilt_deg >= 1.5:
		parts.append(_t("DIR_TILTS") % _num(mv.tilt_deg, 0))
	if abs(mv.scale[1] - mv.scale[0]) >= 0.02:
		parts.append(_t("DIR_SCALE") % [_num(mv.scale[0], 2), _num(mv.scale[1], 2)])
	return ", ".join(parts)


static func _place(third: Array) -> String:
	return "%s, %s" % [_t("DIR_POS_H_" + third[0]), _t("DIR_POS_V_" + third[1])]


## Um elemento num instante, em palavras: onde está, que tamanho tem e a que distância.
static func framing_text(it: Dictionary) -> String:
	if not it.get("visible", true):
		return _t("DIR_OFF_SCREEN")
	var parts := PackedStringArray()
	if it.has("shot"):
		parts.append(_t("DIR_SHOT_" + it.shot))
		parts.append(_t("DIR_FACING_" + it.facing))
	if it.height >= 1.0 and it.width >= 1.0:
		parts.append(_t("DIR_FILLS"))
	else:
		parts.append(_place(Framing.thirds(Vector2(it.center[0], it.center[1]))))
		parts.append(_t("DIR_HEIGHT") % _num(it.height * 100.0, 0))
	parts.append(_t("DIR_DISTANCE") % _num(it.distance_m))
	if not it.cut.is_empty():
		var sides := PackedStringArray()
		for s in it.cut:
			sides.append(_t("DIR_VIA_" + s))
		parts.append(_t("DIR_CUT") % ", ".join(sides))
	return "; ".join(parts)


static func _overview(sc: Dictionary, t: float) -> String:
	var best := {}
	for s in sc.samples:
		if best.is_empty() or abs(float(s.t) - t) < abs(float(best.t) - t):
			best = s
	if best.is_empty() or best.items.is_empty():
		return ""
	var parts := PackedStringArray()
	var fills := PackedStringArray()   # o que ocupa o quadro inteiro (chão, mar, céu) vai junto, no fim
	for it in best.items:
		if it.height >= 1.0 and it.width >= 1.0:
			fills.append(it.el)
		else:
			parts.append("%s (%s)" % [it.el, framing_text(it)])
	if not fills.is_empty():
		parts.append("%s: %s" % [_t("DIR_FILLS"), ", ".join(fills)])
	return "%s: %s." % [_t("DIR_FRAMING"), "; ".join(parts)]


static func _md_timeline(L: PackedStringArray, sc: Dictionary) -> void:
	var rows := []   # [tempo, ordem, texto]
	rows.append([float(sc.start), 0, "%s. %s" % [_t("DIR_START"), _overview(sc, sc.start)]])
	for e in sc.elements:
		for x in e.enters:
			rows.append([float(x.t), 1, "%s %s." % [e.title, _t("DIR_ENTERS") % _t("DIR_VIA_" + x.side)]])
		for x in e.exits:
			rows.append([float(x.t), 1, "%s %s. %s" % [e.title, _t("DIR_EXITS") % _t("DIR_VIA_" + x.side), _t("DIR_GONE")]])
	for ev in sc.events:
		var text := "**%s:** %s" % [ev.who, ev.note]
		if ev.has("framing"):
			text += " (%s)" % framing_text(ev.framing)
		rows.append([float(ev.t), 2, text])
	rows.append([float(sc.end), 3, "%s. %s" % [_t("DIR_END"), _overview(sc, sc.end)]])
	rows.sort_custom(func(a, b): return a[0] < b[0] if a[0] != b[0] else a[1] < b[1])
	L.append("**%s:**" % _t("DIR_TIMELINE"))
	L.append("")
	for r in rows:
		var frame: int = clampi(int(round(r[0] * float(sc.fps))), sc.frames[0], sc.frames[1])
		L.append("- **%s** (%s %d) %s" % [timecode(r[0]), _t("DIR_FRAME_ABBR"), frame, r[2]])
