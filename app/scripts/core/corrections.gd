class_name Corrections
extends RefCounted
## Correções no vídeo que a IA gerou: a pessoa importa o filme, marca os erros (instante, área do
## quadro e texto) e exporta um pacote só com o que precisa ser refeito. Ficam no projeto, em
## data.corrections = {"video": {...}, "round": n, "items": [...]}. Funções puras.

const FORMAT := "cenaria-correcoes"
const VERSION := 1
const DIR := "user://correcoes"
const REVIEW_FPS := 12       # quadros por segundo da cópia que o app usa para pausar e marcar
const REVIEW_EDGE := 960     # lado maior dessa cópia
const TYPES := ["look", "scene"]   # aparência (vira texto) ou posição/câmera/tempo (ajustado na cena 3D)
const MATCH_TOLERANCE := 1.0  # s: vídeo e filme 3D com durações mais distantes que isso não se alinham


static func _t(key: String) -> String:
	return TranslationServer.translate(key)


static func items(data: Dictionary) -> Array:
	return data.get("corrections", {}).get("items", [])


static func video(data: Dictionary) -> Dictionary:
	return data.get("corrections", {}).get("video", {})


static func _root(data: Dictionary) -> Dictionary:
	if not data.has("corrections"):
		data["corrections"] = {"round": 1, "video": {}, "items": []}
	return data.corrections


## Um filme novo substitui o anterior e começa uma rodada: as marcas do anterior não valem nele.
static func set_video(data: Dictionary, info: Dictionary) -> void:
	var root := _root(data)
	if not root.get("video", {}).is_empty() and not root.get("items", []).is_empty():
		root.round = int(root.get("round", 1)) + 1
	root.video = info
	root.items = []


## area: Rect2 em frações do quadro (0 a 1); sem tamanho = o quadro inteiro.
static func add(data: Dictionary, id: String, start: float, end: float, type: String, text: String, area := Rect2()) -> Dictionary:
	var a := area.abs().intersection(Rect2(0, 0, 1, 1))
	var item := {"id": id, "start": snappedf(min(start, end), 0.001), "end": snappedf(max(start, end), 0.001),
		"type": type if type in TYPES else TYPES[0], "text": text.strip_edges(),
		"area": [] if a.size.x < 0.005 or a.size.y < 0.005 else [snappedf(a.position.x, 0.0001), snappedf(a.position.y, 0.0001), snappedf(a.size.x, 0.0001), snappedf(a.size.y, 0.0001)]}
	var root := _root(data)
	root.items.append(item)
	root.items.sort_custom(func(x, y): return x.start < y.start)
	return item


static func remove(data: Dictionary, id: String) -> void:
	var root := _root(data)
	root.items = root.items.filter(func(i): return i.id != id)


## O vídeo gerado corresponde ao filme 3D do projeto? Só então as tomadas 3D vão no pacote.
static func matches(video_seconds: float, film_seconds: float) -> bool:
	return video_seconds > 0.0 and abs(video_seconds - film_seconds) <= MATCH_TOLERANCE


## A proporção do projeto mais próxima da do vídeo: a prévia e as tomadas saem no formato dele.
static func aspect_of(width: int, height: int, fallback: String) -> String:
	if width <= 0 or height <= 0:
		return fallback
	var best := fallback
	var diff := 1e9
	for a in ["16:9", "2.39:1", "1.85:1", "4:3", "1:1", "9:16"]:
		var size := Recorder.output_size(a, 1080)
		var d: float = abs(log(float(size.x) / size.y) - log(float(width) / height))
		if d < diff:
			diff = d
			best = a
	return best


## Tomadas (de Shots.plan) em que cai alguma correção: {índice da tomada: [números das correções]}.
## Os números são a posição na lista (1, 2, 3…). O que passa do fim do filme vai para a última.
static func affected(plan: Array, list: Array) -> Dictionary:
	var out := {}
	if plan.is_empty():
		return out
	var film_end := float(plan[-1].end)
	for n in list.size():
		var start: float = min(float(list[n].start), film_end - 0.001)
		var end: float = max(float(list[n].end), start)
		for shot in plan:
			# o instante exato da emenda pertence à tomada que começa ali
			if start < float(shot.end) - 0.0005 and (end > float(shot.start) + 0.0005 or start >= float(shot.start) - 0.0005):
				if not out.has(shot.index):
					out[shot.index] = []
				out[shot.index].append(n + 1)
	return out


static func range_text(item: Dictionary) -> String:
	var a := Direction.timecode(float(item.start))
	return a if float(item.end) - float(item.start) < 0.001 else "%s–%s" % [a, Direction.timecode(float(item.end))]


## Onde fica a área marcada, em palavras e em porcentagem, para quem só lê o texto.
static func area_text(area: Array) -> String:
	if area.size() != 4:
		return _t("FIX_AREA_ALL")
	var cx := float(area[0]) + float(area[2]) * 0.5
	var cy := float(area[1]) + float(area[3]) * 0.5
	var h := _t("FIX_LEFT" if cx < 0.34 else ("FIX_RIGHT" if cx > 0.66 else "FIX_CENTER"))
	var v := _t("FIX_TOP" if cy < 0.34 else ("FIX_BOTTOM" if cy > 0.66 else "FIX_MIDDLE"))
	return "%s, %s (x %d–%d%%, y %d–%d%%)" % [v, h, roundi(area[0] * 100), roundi((area[0] + area[2]) * 100),
		roundi(area[1] * 100), roundi((area[1] + area[3]) * 100)]


static func line(n: int, item: Dictionary) -> String:
	return "%d. **%s** · %s · %s: %s" % [n, range_text(item), _t("FIX_TYPE_" + String(item.type)), area_text(item.area), item.text]


## Seção acrescentada ao prompt.md de uma tomada afetada. start: começo da tomada no filme.
static func prompt_section(numbers: Array, list: Array, start: float) -> String:
	var L := PackedStringArray(["", "## " + _t("FIX_PROMPT_TITLE"), ""])
	for n in numbers:
		var item: Dictionary = list[n - 1]
		L.append(line(n, item))
		L.append("   - " + _t("FIX_IN_SHOT") % [Direction.timecode(max(float(item.start) - start, 0.0)), "correcoes/%02d" % n])
	L.append("")
	L.append(_t("FIX_KEEP"))
	return "\n".join(L) + "\n"


static func readme(pack: Dictionary) -> String:
	var L := PackedStringArray()
	L.append("# " + _t("FIX_PKG_TITLE") % [pack.project, int(pack.round)])
	L.append("")
	L.append(_t("FIX_PKG_INTRO") % [pack.video.name, Direction.timecode(float(pack.video.duration)), pack.video.width, pack.video.height])
	L.append("")
	var rules := ["FIX_RULE_1", "FIX_RULE_2", "FIX_RULE_3"]
	rules.append("FIX_RULE_SHOTS" if not pack.shots.is_empty() else "FIX_RULE_NO_SHOTS")
	for i in rules.size():
		L.append("%d. %s" % [i + 1, _t(rules[i])])
	L.append("")
	L.append("## " + _t("FIX_LIST"))
	L.append("")
	for i in pack.items.size():
		L.append(line(i + 1, pack.items[i]))
	if not pack.shots.is_empty():
		L.append("")
		L.append("## " + _t("FIX_SHOTS"))
		L.append("")
		for s in pack.shots:
			var nums := PackedStringArray()
			for n in s.corrections:
				nums.append(str(n))
			L.append("- `%s`: %s–%s, %s %s" % [s.dir, Direction.timecode(float(s.start)), Direction.timecode(float(s.end)), _t("FIX_ITEMS"), ", ".join(nums)])
	return "\n".join(L) + "\n"


## Cópia do quadro com a área marcada em vermelho.
static func mark(frame: Image, area: Array) -> Image:
	var out: Image = frame.duplicate()
	if area.size() != 4:
		return out
	out.convert(Image.FORMAT_RGB8)
	var w := out.get_width()
	var h := out.get_height()
	var r := Rect2i(int(area[0] * w), int(area[1] * h), max(int(area[2] * w), 1), max(int(area[3] * h), 1))
	var t: int = max(int(min(w, h) / 150.0), 2)
	var red := Color("#ff2d2d")
	for bar in [Rect2i(r.position.x - t, r.position.y - t, r.size.x + t * 2, t), Rect2i(r.position.x - t, r.end.y, r.size.x + t * 2, t),
			Rect2i(r.position.x - t, r.position.y, t, r.size.y), Rect2i(r.end.x, r.position.y, t, r.size.y)]:
		out.fill_rect(bar, red)
	return out
