class_name Shots
extends RefCounted
## Divide o filme em tomadas que um modelo de vídeo aceita gerar de uma vez. O perfil do modelo
## (data/model_profiles.json) diz fps, duração mínima e máxima, grade de quadros e tamanho: trocar
## de modelo é trocar o perfil. Funções puras.

const PROFILES := "res://data/model_profiles.json"


static func profiles() -> Array:
	var data = JSON.parse_string(FileAccess.get_file_as_string(PROFILES))
	return data if data is Array else []


## Quadros que o modelo vai gerar para `content` quadros de filme (grade step*k + offset, com mínimo).
static func gen_frames(content: int, profile: Dictionary) -> int:
	var step: int = max(int(profile.get("grid_step", 1)), 1)
	var offset := int(profile.get("grid_offset", 0))
	var n: int = max(content, int(profile.get("min_frames", 1)))
	return int(ceil(float(n - offset) / step)) * step + offset


## Largura e altura do perfil para a proporção do filme.
static func size(aspect: String, profile: Dictionary) -> Vector2i:
	var base := Vector2(Recorder.output_size(aspect, 1080))
	var mult: int = max(int(profile.get("size_multiple", 2)), 2)
	var area := float(profile.get("max_area", 1920 * 1080))
	var k: float = min(float(profile.get("short_edge", 720)) / min(base.x, base.y), sqrt(area / (base.x * base.y)))
	var w: int = int(round(base.x * k / mult)) * mult
	var h: int = int(round(base.y * k / mult)) * mult
	while w * h > int(area):
		if w >= h:
			w -= mult
		else:
			h -= mult
	return Vector2i(w, h)


## scenes: [{clip, take, start}] na ordem do filme. Devolve as tomadas:
## {index, join: "start"|"cut"|"continue", start, end (s do filme), pieces: [{scene, in, out}],
## frames (do filme), gen_frames (que o modelo gera)}.
## Cena longa vira pedaços iguais; cenas curtas que seguem sem corte são juntadas.
static func plan(scenes: Array, profile: Dictionary) -> Array:
	var fps: int = max(int(profile.get("fps", 24)), 1)
	var max_frames := int(profile.get("max_frames", 1 << 30))
	var min_frames := int(profile.get("min_frames", 1))
	var out := []
	for i in scenes.size():
		var sc: Dictionary = scenes[i]
		var t_in := float(sc.clip["in"])
		var len: float = float(sc.clip.out) - t_in
		var start := float(sc.start)
		var join := "start" if i == 0 else ("continue" if Direction._continues(scenes[i - 1], sc) else "cut")
		var n: int = max(int(ceil(float(_frames(start, start + len, fps)) / max_frames)), 1)
		if n == 1 and join == "continue" and not out.is_empty():
			var prev: Dictionary = out[-1]
			var joined := _frames(prev.start, start + len, fps)
			if joined <= max_frames and (prev.frames < min_frames or _frames(start, start + len, fps) < min_frames):
				prev.pieces.append({"scene": i, "in": t_in, "out": t_in + len})
				prev.end = start + len
				prev.frames = joined
				prev.gen_frames = gen_frames(joined, profile)
				continue
		for p in n:
			var a: float = len * p / n
			var b: float = len * (p + 1) / n
			var frames := _frames(start + a, start + b, fps)
			out.append({"index": out.size() + 1, "join": join if p == 0 else "continue",
				"start": start + a, "end": start + b, "pieces": [{"scene": i, "in": t_in + a, "out": t_in + b}],
				"frames": frames, "gen_frames": gen_frames(frames, profile)})
	return out


static func _frames(from: float, to: float, fps: int) -> int:
	return max(int(round(to * fps)) - int(round(from * fps)), 1)


## As cenas de uma tomada, prontas para Direction.build (tempos a partir do começo da tomada).
static func scenes_of(shot: Dictionary, scenes: Array) -> Array:
	var out := []
	var acc := 0.0
	for p in shot.pieces:
		var sc: Dictionary = scenes[p.scene]
		var clip: Dictionary = sc.clip.duplicate()
		clip["in"] = p["in"]
		clip.out = p.out
		out.append(sc.merged({"clip": clip, "start": acc}, true))
		acc += float(p.out) - float(p["in"])
	return out
