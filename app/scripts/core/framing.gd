class_name Framing
extends RefCounted
## Onde uma coisa aparece no quadro da câmera que grava. Funções puras, sem nós.
## A câmera olha para -Z e o campo de visão é o horizontal (KEEP_WIDTH), como nas câmeras da cena.
## Tela: x de 0 (esquerda) a 1 (direita), y de 0 (alto) a 1 (baixo).

const SENSOR_WIDTH_MM := 24.89  # Super 35, o mesmo sensor das câmeras da cena
const NEAR := 0.05
const MIN_ON_SCREEN := 0.003    # menor que isso (uns 3 px em 1080p) conta como fora de quadro


static func fov_for_lens(mm: float) -> float:
	return rad_to_deg(2.0 * atan(SENSOR_WIDTH_MM / (2.0 * max(mm, 1.0))))


## Transformação de um elemento a partir dos valores de keyframe (posição, rotação em graus, escala).
static func xform(pos: Vector3, rot_deg: Vector3, scale := Vector3.ONE) -> Transform3D:
	return Transform3D(Basis.from_euler(rot_deg * PI / 180.0) * Basis.from_scale(scale), pos)


## Os 8 cantos de uma caixa local levados para o mundo pela transformação do elemento.
static func corners(xf: Transform3D, box: AABB) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in 8:
		out.append(xf * (box.position + Vector3(box.size.x * (i & 1), box.size.y * ((i >> 1) & 1), box.size.z * ((i >> 2) & 1))))
	return out


## Projeta pontos do mundo na tela. Devolve:
##  visible   aparece no quadro (à frente da câmera e tocando a área da tela)
##  box       retângulo na tela cortado pelas bordas (Rect2 em 0..1)
##  raw       retângulo sem cortar (pode passar das bordas)
##  inside    fração do retângulo que está dentro do quadro (1 = inteiro)
##  cut       bordas que cortam o objeto: "left", "right", "top", "bottom"
##  distance  distância da câmera ao centro dos pontos, em metros
static func project(cam: Transform3D, fov_h_deg: float, aspect: float, points: PackedVector3Array) -> Dictionary:
	var inv := cam.affine_inverse()
	var tx: float = tan(deg_to_rad(fov_h_deg) * 0.5)
	var ty: float = tx / max(aspect, 0.01)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var front := 0
	var center := Vector3.ZERO
	for p in points:
		center += p
		var q: Vector3 = inv * p
		var z: float = -q.z
		if z > NEAR:
			front += 1
		z = max(z, NEAR)   # ponto atrás da câmera: fica colado no plano dela e estoura para fora da tela
		var s := Vector2(0.5 + q.x / (z * tx) * 0.5, 0.5 - q.y / (z * ty) * 0.5)
		lo = Vector2(min(lo.x, s.x), min(lo.y, s.y))
		hi = Vector2(max(hi.x, s.x), max(hi.y, s.y))
	var n: int = max(points.size(), 1)
	var out := {"visible": false, "box": Rect2(), "raw": Rect2(), "inside": 0.0, "cut": [], "distance": cam.origin.distance_to(center / n)}
	if front == 0 or points.is_empty():
		return out
	var raw := Rect2(lo, hi - lo)
	var box := raw.intersection(Rect2(0, 0, 1, 1))
	out.raw = raw
	out.box = box
	out.visible = box.size.x >= MIN_ON_SCREEN and box.size.y >= MIN_ON_SCREEN
	var area: float = raw.size.x * raw.size.y
	out.inside = clamp(box.size.x * box.size.y / area, 0.0, 1.0) if area > 0.0 else 0.0
	if out.visible:
		if raw.position.x < -0.002:
			out.cut.append("left")
		if raw.end.x > 1.002:
			out.cut.append("right")
		if raw.position.y < -0.002:
			out.cut.append("top")
		if raw.end.y > 1.002:
			out.cut.append("bottom")
	return out


## Terço da tela onde está um ponto: ["left" | "center" | "right", "top" | "middle" | "bottom"].
static func thirds(c: Vector2) -> Array:
	return ["left" if c.x < 1.0 / 3.0 else ("right" if c.x > 2.0 / 3.0 else "center"),
		"top" if c.y < 1.0 / 3.0 else ("bottom" if c.y > 2.0 / 3.0 else "middle")]


## Borda mais próxima de um ponto da tela: por onde uma coisa entra ou sai de quadro.
static func nearest_edge(c: Vector2) -> String:
	var d := {"left": c.x, "right": 1.0 - c.x, "top": c.y, "bottom": 1.0 - c.y}
	var best := "left"
	for k in d:
		if float(d[k]) < float(d[best]):
			best = k
	return best


## Plano de um personagem pela altura do corpo inteiro em relação ao quadro (sem cortar pelas bordas).
static func shot(body_height: float) -> String:
	if body_height < 0.15:
		return "extreme_wide"
	if body_height < 0.45:
		return "wide"
	if body_height < 0.95:
		return "full"
	if body_height < 1.5:
		return "american"
	if body_height < 2.4:
		return "medium"
	if body_height < 4.0:
		return "closeup"
	return "extreme_closeup"


## Para onde um personagem está virado em relação à câmera. A frente dele é o próprio -Z.
## "front" (de frente), "back" (de costas), "left" / "right" (de perfil, olhando para esse lado da tela).
static func facing(cam: Transform3D, el: Transform3D) -> String:
	var f := -el.basis.z
	f.y = 0.0
	var to_cam := cam.origin - el.origin
	to_cam.y = 0.0
	if f.length() < 0.0001 or to_cam.length() < 0.0001:
		return "front"
	var d := f.normalized().dot(to_cam.normalized())
	if d > 0.7:
		return "front"
	if d < -0.7:
		return "back"
	return "right" if f.dot(cam.basis.x) > 0.0 else "left"
