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

const NATIVE_SINGLETON := "CenariaVideo"

var recording := false


## sample_fn: Callable(t: float) que posiciona tudo (câmera, objetos, luzes) no tempo t.
func record(viewport: SubViewport, sample_fn: Callable, duration: float, fps: int, output_path: String, out_size := Vector2i.ZERO) -> void:
	if recording:
		return
	recording = true
	var total := int(ceil(duration * fps))
	# grava no tamanho do formato escolhido, não no tamanho da tela
	var container := viewport.get_parent() as SubViewportContainer
	var was_stretch := container != null and container.stretch
	if container:
		container.stretch = false
	var previous_size := viewport.size
	if out_size != Vector2i.ZERO:
		viewport.size = out_size
	var size := viewport.size
	var native: Object = Engine.get_singleton(NATIVE_SINGLETON) if Engine.has_singleton(NATIVE_SINGLETON) else null
	var png_dir := ""
	if native:
		var err: String = native.begin(output_path, size.x, size.y, fps, _bitrate(size))
		if err != "":
			_done("", "codificador nativo: " + err)
			return
	else:
		png_dir = output_path.get_basename() + "_frames"
		DirAccess.make_dir_recursive_absolute(png_dir)

	var previous_mode := viewport.render_target_update_mode
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	for i in total:
		sample_fn.call(float(i) / fps)
		await RenderingServer.frame_post_draw
		var img := viewport.get_texture().get_image()
		if native:
			img.convert(Image.FORMAT_RGBA8)
			var ferr: String = native.add_frame(img.get_data(), i)
			if ferr != "":
				native.finish()
				viewport.render_target_update_mode = previous_mode
				viewport.size = previous_size
				if container:
					container.stretch = was_stretch
				_done("", "quadro %d: %s" % [i, ferr])
				return
		else:
			img.save_png("%s/%05d.png" % [png_dir, i])
		progress.emit(i + 1, total)
	viewport.render_target_update_mode = previous_mode
	viewport.size = previous_size
	if container:
		container.stretch = was_stretch

	if native:
		var err2: String = native.finish()
		_done(output_path if err2 == "" else "", err2)
	else:
		_done(png_dir, "")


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
