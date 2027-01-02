class_name VideoFrames
extends Node
## Transforma o vídeo gerado pela IA numa sequência de JPEG, para pausar e marcar com precisão
## (o Godot não toca MP4). No iPad e no Android quem decodifica é o plugin nativo; no computador,
## o ffmpeg que acompanha o app.

signal progress(done: int, total: int)   # total 0 quando ainda não se sabe


static func frame_path(dir: String, i: int) -> String:
	return "%s/%05d.jpg" % [dir, i]


static func count(dir: String) -> int:
	var n := 0
	for f in DirAccess.get_files_at(dir):
		if f.get_extension() == "jpg":
			n += 1
	return n


static func _native() -> Object:
	if not Engine.has_singleton(Recorder.NATIVE_SINGLETON):
		return null
	var plugin := Engine.get_singleton(Recorder.NATIVE_SINGLETON)
	# no Android o has_method não enxerga os métodos do plugin: o sinal, sim
	return plugin if plugin.has_signal("frames_done") else null


static func ffmpeg() -> String:
	var path := Recorder.ffmpeg_path()
	# rodando pelo editor no computador: usa o ffmpeg do sistema, se houver
	if path == "" and OS.has_feature("editor") and OS.has_feature("pc"):
		var out := []
		if OS.execute("ffmpeg", ["-version"], out) == 0:
			return "ffmpeg"
	return path


## Extrai os quadros de `source` (caminho de arquivo) para a pasta `dir`, que precisa estar vazia.
## Devolve "" ou o erro.
func extract(source: String, dir: String, fps: int, max_edge: int) -> String:
	DirAccess.make_dir_recursive_absolute(dir)
	var abs_dir := ProjectSettings.globalize_path(dir)
	var abs_source := ProjectSettings.globalize_path(source)
	var plugin := _native()
	if plugin != null:
		var result := []
		var on_done := func(error: String): result.append(error)
		var on_progress := func(done: int, total: int): progress.emit(done, total)
		plugin.connect("frames_done", on_done)
		plugin.connect("frames_progress", on_progress)
		plugin.extract_frames(abs_source, abs_dir, fps, max_edge)
		while result.is_empty():
			await get_tree().process_frame
		plugin.disconnect("frames_done", on_done)
		plugin.disconnect("frames_progress", on_progress)
		return result[0] if result[0] != "" or count(dir) > 0 else "nenhum quadro no vídeo"
	var bin := ffmpeg()
	if bin == "":
		return "ffmpeg não encontrado"
	var args := ["-y", "-loglevel", "error", "-i", abs_source, "-an", "-vf",
		"fps=%d,scale=%d:%d:force_original_aspect_ratio=decrease:force_divisible_by=2" % [fps, max_edge, max_edge],
		"-q:v", "4", "-start_number", "0", abs_dir.path_join("%05d.jpg")]
	var result := []
	var out := []
	var job := Thread.new()
	job.start(func(): result.append(OS.execute(bin, args, out, true)))
	var ticks := 0
	while job.is_alive():
		await get_tree().process_frame
		ticks += 1
		if ticks % 15 == 0:
			progress.emit(count(dir), 0)
	job.wait_to_finish()
	if result.is_empty() or result[0] != 0 or count(dir) == 0:
		return "ffmpeg: " + " ".join(PackedStringArray(out)).strip_edges().right(200)
	return ""
