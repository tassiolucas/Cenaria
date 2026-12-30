class_name Recorder
extends Node
## Grava um take quadro a quadro, sem perder frames: avança o tempo da cena em passos fixos
## (1/fps), espera o quadro ser desenhado, lê a imagem do viewport e entrega ao codificador.
##
## Codificadores:
##  - nativo (singleton "CenariaVideo"): AVFoundation no iOS, MediaCodec no Android → MP4
##  - sequência de PNG: fallback para desktop e CI (o MP4 é montado depois com ffmpeg)

signal progress(frame: int, total: int)
signal finished(output_path: String, error: String)
signal encoding   # os quadros acabaram e o ffmpeg está montando o vídeo (só no computador)

const NATIVE_SINGLETON := "CenariaVideo"

var recording := false
## Quadros a desenhar sem capturar antes do próximo. Depois que o cenário é remontado, o primeiro
## quadro sai sem sombras: quem remonta pede a espera, para esse quadro nunca entrar no vídeo.
const SETTLE_FRAMES := 3
var settle := 0
var _viewport: SubViewport
var _container: SubViewportContainer
var _was_stretch := false
var _previous_size := Vector2i.ZERO
var _previous_mode := SubViewport.UPDATE_WHEN_VISIBLE


## Põe o viewport no tamanho do vídeo (não no tamanho da tela) e desenhando sempre.
func _open(viewport: SubViewport, out_size: Vector2i) -> void:
	_viewport = viewport
	_container = viewport.get_parent() as SubViewportContainer
	_was_stretch = _container != null and _container.stretch
	if _container:
		_container.stretch = false
	_previous_size = viewport.size
	if out_size != Vector2i.ZERO:
		viewport.size = out_size
	settle = SETTLE_FRAMES
	_previous_mode = viewport.render_target_update_mode
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS


## Espera o quadro da amostra atual ficar pronto, mais os quadros de acomodação pedidos.
func _drawn() -> void:
	while settle > 0:
		settle -= 1
		await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw


func _close() -> void:
	_viewport.render_target_update_mode = _previous_mode
	_viewport.size = _previous_size
	if _container:
		_container.stretch = _was_stretch


## sample_fn: Callable(t: float) que posiciona tudo (câmera, objetos, luzes) no tempo t.
func record(viewport: SubViewport, sample_fn: Callable, duration: float, fps: int, output_path: String, out_size := Vector2i.ZERO) -> void:
	if recording:
		return
	recording = true
	var total := int(ceil(duration * fps))
	_open(viewport, out_size)
	var size := viewport.size
	var native: Object = Engine.get_singleton(NATIVE_SINGLETON) if Engine.has_singleton(NATIVE_SINGLETON) else null
	var png_dir := ""
	if native:
		var err: String = native.begin(output_path, size.x, size.y, fps, _bitrate(size))
		if err != "":
			_close()
			_done("", "codificador nativo: " + err)
			return
	else:
		png_dir = output_path.get_basename() + "_frames"
		DirAccess.make_dir_recursive_absolute(png_dir)

	for i in total:
		sample_fn.call(float(i) / fps)
		await _drawn()
		var img := viewport.get_texture().get_image()
		if native:
			img.convert(Image.FORMAT_RGBA8)
			var ferr: String = native.add_frame(img.get_data(), i)
			if ferr != "":
				native.finish()
				_close()
				_done("", "quadro %d: %s" % [i, ferr])
				return
		else:
			img.save_png("%s/%05d.png" % [png_dir, i])
		progress.emit(i + 1, total)
	_close()

	if native:
		var err2: String = native.finish()
		_done(output_path if err2 == "" else "", err2)
		return
	var ffmpeg := ffmpeg_path()
	if ffmpeg == "":
		_done(png_dir, "")   # sem ffmpeg (desenvolvimento e CI): ficam os quadros
		return
	encoding.emit()
	var job := Thread.new()
	var result := []
	job.start(func(): result.append(encode(ffmpeg, png_dir, fps, output_path)))
	while job.is_alive():
		await get_tree().process_frame
	job.wait_to_finish()
	var enc_err: String = result[0] if not result.is_empty() else "ffmpeg não respondeu"
	if enc_err == "":
		for f in DirAccess.get_files_at(png_dir):
			DirAccess.remove_absolute(png_dir.path_join(f))
		DirAccess.remove_absolute(png_dir)
	_done(output_path if enc_err == "" else png_dir, enc_err)


## O ffmpeg que acompanha o app no computador: fica ao lado do executável. Para testar, a variável
## de ambiente CENARIA_FFMPEG aponta para outro. "" quando não há.
static func ffmpeg_path() -> String:
	var env := OS.get_environment("CENARIA_FFMPEG")
	if env != "":
		return env
	if not OS.has_feature("pc") or OS.has_feature("editor"):
		return ""
	var beside := OS.get_executable_path().get_base_dir().path_join("ffmpeg.exe" if OS.has_feature("windows") else "ffmpeg")
	return beside if FileAccess.file_exists(beside) else ""


## Monta o MP4 a partir dos quadros. Tenta os codificadores H.264 que o ffmpeg tiver e, por último,
## MPEG-4, que sempre existe. Devolve "" ou o erro.
static func encode(ffmpeg: String, png_dir: String, fps: int, output_path: String) -> String:
	var last := ""
	for codec in [["libx264", "-crf", "18", "-preset", "medium"], ["libopenh264", "-b:v", "8M"], ["h264_mf", "-b:v", "8M"], ["mpeg4", "-q:v", "3"]]:
		var args := ["-y", "-loglevel", "error", "-framerate", str(fps), "-i", png_dir.path_join("%05d.png"), "-c:v"]
		args.append_array(codec)
		args.append_array(["-pix_fmt", "yuv420p", "-movflags", "+faststart", output_path])
		var out := []
		var code := OS.execute(ffmpeg, args, out, true)
		if code == 0 and FileAccess.file_exists(output_path) and FileAccess.get_file_as_bytes(output_path).size() > 1000:
			return ""
		last = "%s: %s" % [codec[0], " ".join(PackedStringArray(out)).strip_edges().right(200)]
	return "ffmpeg: " + last


## Salva quadros soltos nos tempos pedidos, no tamanho do vídeo: os quadros de referência do roteiro.
## shots: [{"t": tempo para sample_fn, "path": arquivo .jpg ou .png}]. Devolve quantos salvou.
func stills(viewport: SubViewport, sample_fn: Callable, shots: Array, out_size := Vector2i.ZERO) -> int:
	if recording or shots.is_empty():
		return 0
	recording = true
	_open(viewport, out_size)
	var saved := 0
	for i in shots.size():
		sample_fn.call(float(shots[i].t))
		await _drawn()
		var img := viewport.get_texture().get_image()
		var path := String(shots[i].path)
		var err: Error = img.save_png(path) if path.get_extension().to_lower() == "png" else img.save_jpg(path, 0.9)
		if err == OK:
			saved += 1
		progress.emit(i + 1, shots.size())
	_close()
	recording = false
	return saved


func _bitrate(size: Vector2i) -> int:
	# ~0,1 bit por pixel por quadro a 30 fps: 1080p ≈ 6 Mbps, 4K ≈ 25 Mbps
	return int(size.x * size.y * 30 * 0.1)


func _done(path: String, error: String) -> void:
	recording = false
	finished.emit(path, error)


## Resoluções por formato. A altura é sempre par (exigência dos codificadores H.264).
static func output_size(aspect: String, height_class: int) -> Vector2i:
	var ratios := {"16:9": 16.0 / 9.0, "9:16": 9.0 / 16.0, "1:1": 1.0, "4:3": 4.0 / 3.0, "1.85:1": 1.85, "2.39:1": 2.39}
	var r: float = ratios.get(aspect, 16.0 / 9.0)
	var w: int
	var h: int
	if r >= 16.0 / 9.0:
		# panorâmicos usam a largura do 16:9 (1080p → 1920 px de largura; 2.39:1 → 1920x804)
		w = int(round(height_class * 16.0 / 9.0))
		h = int(round(w / r))
	elif r >= 1.0:
		h = height_class
		w = int(round(h * r))
	else:
		w = height_class
		h = int(round(w / r))
	return Vector2i(w - w % 2, h - h % 2)
