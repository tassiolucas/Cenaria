class_name OrbitCam
extends RefCounted
## Câmera de órbita: gira em volta de um ponto (pivô), arrasta (pan) e aproxima (zoom).
## Serve tanto para a vista livre quanto para pilotar uma câmera da cena.

var pivot := Vector3(0, 0.8, 0)
var yaw := deg_to_rad(60.0)
var pitch := deg_to_rad(-22.0)
var distance := 8.5


func xform() -> Transform3D:
	var b := Basis.from_euler(Vector3(pitch, yaw, 0))
	return Transform3D(b, pivot + b.z * distance)


## Assume uma transformação existente, com o pivô `dist` metros à frente.
func from_xform(t: Transform3D, dist := 4.0) -> void:
	var e := t.basis.get_euler()
	pitch = e.x
	yaw = e.y
	distance = dist
	pivot = t.origin - t.basis.z * dist


func orbit(dx: float, dy: float) -> void:
	yaw -= dx * 0.008
	pitch = clamp(pitch - dy * 0.008, deg_to_rad(-89), deg_to_rad(89))


func pan(dx: float, dy: float) -> void:
	var b := Basis.from_euler(Vector3(pitch, yaw, 0))
	var k := distance * 0.0016
	pivot += (-b.x * dx + b.y * dy) * k


func zoom(factor: float) -> void:
	distance = clamp(distance * factor, 0.3, 80.0)


## Andar para frente/trás sem mudar o pivô de rotação relativo (estilo dolly).
func dolly(amount: float) -> void:
	var b := Basis.from_euler(Vector3(pitch, yaw, 0))
	pivot -= b.z * amount


## Olhar em volta sem sair do lugar (pan/tilt de uma câmera da cena).
func look(dx: float, dy: float) -> void:
	var origin := xform().origin
	yaw -= dx * 0.005
	pitch = clamp(pitch - dy * 0.005, deg_to_rad(-89), deg_to_rad(89))
	var b := Basis.from_euler(Vector3(pitch, yaw, 0))
	pivot = origin - b.z * distance
