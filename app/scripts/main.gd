extends Control
## Cena de prova técnica: monta um cenário simples, câmera em caminho e botão de gravar.
## Linha de comando: `-- --record-test` grava 2 s e fecha (usado no desktop e no CI).

var viewport: SubViewport
var world: Node3D
var rig: CameraRig
var recorder: Recorder
var status_label: Label
var record_button: Button


func _ready() -> void:
	_build_viewport()
	_build_world()
	_build_ui()
	recorder = Recorder.new()
	add_child(recorder)
	recorder.progress.connect(func(f, total): status_label.text = "%s %d/%d" % [tr("RECORDING"), f, total])
	recorder.finished.connect(_on_recorded)
	if "--record-test" in OS.get_cmdline_user_args():
		_start_recording.call_deferred(2.0, 30)


func _build_viewport() -> void:
	var container := SubViewportContainer.new()
	container.stretch = true
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(container)
	viewport = SubViewport.new()
	viewport.size = Recorder.output_size("16:9", 720)
	viewport.msaa_3d = Viewport.MSAA_2X
	container.add_child(viewport)


func _build_world() -> void:
	world = Node3D.new()
	viewport.add_child(world)

	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#1e2127")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("#8a93a3")
	env.environment.ambient_light_energy = 0.6
	world.add_child(env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.shadow_enabled = true
	world.add_child(sun)

	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(30, 30)
	floor_mesh.mesh = plane
	floor_mesh.material_override = _mat(Color("#3a3f47"))
	world.add_child(floor_mesh)

	# personagem simples (cápsula + cabeça) e uma mesa
	var person := Node3D.new()
	person.name = "Ana"
	var body := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.22
	capsule.height = 1.44
	body.mesh = capsule
	body.position.y = 0.72
	body.material_override = _mat(Color("#e07a5f"))
	person.add_child(body)
	var head := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.14
	sphere.height = 0.28
	head.mesh = sphere
	head.position.y = 1.6
	head.material_override = _mat(Color("#f2cc8f"))
	person.add_child(head)
	world.add_child(person)

	var table := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(1.2, 0.75, 0.8)
	table.mesh = box
	table.position = Vector3(0.9, 0.375, 0)
	table.material_override = _mat(Color("#81b29a"))
	world.add_child(table)

	rig = CameraRig.new()
	rig.duration = 4.0
	rig.look_target = head
	world.add_child(rig)
	var pts := PackedVector3Array()
	for i in 7:
		var a := deg_to_rad(-120.0 + i * 20.0)
		pts.append(Vector3(cos(a) * 3.5, 1.6 - i * 0.05, sin(a) * 3.5))
	rig.set_points(pts)
	rig.sample(0.0)
	rig.camera.current = true


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.85
	return m


func _build_ui() -> void:
	var bar := HBoxContainer.new()
	bar.position = Vector2(24, 24)
	bar.add_theme_constant_override("separation", 12)
	add_child(bar)
	record_button = Button.new()
	record_button.text = tr("RECORD")
	record_button.custom_minimum_size = Vector2(160, 64)
	record_button.pressed.connect(func(): _start_recording(rig.duration, 30))
	bar.add_child(record_button)
	status_label = Label.new()
	status_label.add_theme_font_size_override("font_size", 22)
	bar.add_child(status_label)


func _start_recording(duration: float, fps: int) -> void:
	record_button.disabled = true
	var path := OS.get_user_data_dir().path_join("take_%d.mp4" % Time.get_unix_time_from_system())
	recorder.record(viewport, func(t): rig.sample(t * rig.duration / duration), duration, fps, path, Recorder.output_size("16:9", 720))


func _on_recorded(path: String, error: String) -> void:
	record_button.disabled = false
	status_label.text = tr("RECORD_DONE") + ": " + path if error == "" else error
	# no aparelho, copia o MP4 para a galeria para conferir o resultado
	if error == "" and Engine.has_singleton(Recorder.NATIVE_SINGLETON):
		var video: Object = Engine.get_singleton(Recorder.NATIVE_SINGLETON)
		var gerr: String = video.save_to_gallery(path)
		if gerr == "pending":  # iOS: a permissão da galeria é assíncrona
			gerr = await video.gallery_saved
		status_label.text = tr("RECORD_DONE") + (" · " + tr("SAVED_TO_GALLERY") if gerr == "" else " · " + gerr)
	print("RECORDED ", path, " ", error)
	if "--record-test" in OS.get_cmdline_user_args():
		get_tree().quit(0 if error == "" else 1)
