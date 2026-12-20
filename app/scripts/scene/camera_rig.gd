class_name CameraRig
extends Path3D
## Câmera que percorre um caminho (Path3D) ao longo da duração do take.
## O caminho vem dos pontos de keyframe desenhados com caneta ou dedo.

@export var duration := 5.0
@export var look_target: Node3D
@export var focal_length_mm := 35.0
@export var sensor_width_mm := 24.89   # Super 35

var camera: Camera3D


func _init() -> void:
	camera = Camera3D.new()
	camera.name = "Camera"
	add_child(camera)


func _ready() -> void:
	apply_lens()
	sample(0.0)


func apply_lens() -> void:
	# FOV horizontal pela lente; o Godot usa FOV vertical por padrão, então mantemos aspecto horizontal.
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.fov = rad_to_deg(2.0 * atan(sensor_width_mm / (2.0 * focal_length_mm)))


## Posiciona a câmera no tempo t (segundos), com suavização nas pontas.
func sample(t: float) -> void:
	if curve == null or curve.point_count < 2:
		return
	var k: float = clamp(t / max(duration, 0.001), 0.0, 1.0)
	k = k * k * (3.0 - 2.0 * k)
	var length := curve.get_baked_length()
	var local := curve.sample_baked(k * length, true)
	# a câmera é filha do caminho, então trabalhamos no espaço local do Path3D
	var target_local: Vector3
	if look_target and look_target.is_inside_tree() and is_inside_tree():
		target_local = to_local(look_target.global_position)
	else:
		target_local = curve.sample_baked(min(k * length + 0.05, length), true)
		if target_local.distance_to(local) < 0.001:
			target_local = local + Vector3.FORWARD
	var dir := target_local - local
	var up := Vector3.UP if abs(dir.normalized().dot(Vector3.UP)) < 0.999 else Vector3.BACK
	camera.transform = Transform3D(Basis.looking_at(dir, up), local)


## Cria a curva a partir de pontos (ex.: traço do dedo já convertido para o chão + altura).
func set_points(points: PackedVector3Array) -> void:
	var c := Curve3D.new()
	c.bake_interval = 0.05
	for i in points.size():
		var p := points[i]
		var tangent := Vector3.ZERO
		if i > 0 and i < points.size() - 1:
			tangent = (points[i + 1] - points[i - 1]) * 0.25
		c.add_point(p, -tangent, tangent)
	curve = c
