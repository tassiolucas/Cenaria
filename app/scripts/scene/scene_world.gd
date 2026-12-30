class_name SceneWorld
extends Node3D
## Monta os nós 3D a partir dos elementos do take e posiciona tudo num instante t.
## Elementos: objetos (primitivas ou .glb), personagens, câmeras e luzes.

const SENSOR_WIDTH_MM := 24.89  # Super 35

var nodes := {}          # id do elemento -> Node3D raiz
var cams := {}           # id -> Camera3D
var gizmos: Array[Node3D] = []
var selection_box: MeshInstance3D
var _lines_mat: StandardMaterial3D
var _glb_cache := {}
var _env: Environment

const DEFAULT_SKY := "#1e2127"
## Camada dos auxiliares de edição (grade, corpo das câmeras, lâmpadas, caixa de seleção).
## O monitor da câmera não desenha essa camada, então nada disso aparece no que a câmera vê.
const GIZMO_LAYER := 2

## Passadas de guia para a IA de vídeo. "beauty" é a cena normal.
## "depth": cinza pela distância até a câmera, branco = perto, escala logarítmica entre near e far.
## "mask": uma cor chapada por elemento, preto = fundo.
const DEPTH_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
uniform float near_m = 0.5;
uniform float far_m = 100.0;
uniform float probe = -1.0;      // de 0 a 1: pinta tudo com este cinza, para medir como a tela trata a cor
uniform bool to_linear = false;  // a tela converte de linear para sRGB depois: desfaz aqui, para o cinza sair exato
uniform bool disparity = false;  // 1/z normalizado entre near e far, o que os controles de profundidade esperam
void fragment() {
	float z = max(length(VERTEX), near_m);
	float v = 1.0 - clamp(log(z / near_m) / log(far_m / near_m), 0.0, 1.0);
	if (disparity) {
		v = clamp((1.0 / z - 1.0 / far_m) / (1.0 / near_m - 1.0 / far_m), 0.0, 1.0);
	}
	if (probe >= 0.0) {
		v = probe;
	}
	vec3 c = vec3(v);
	if (to_linear) {
		c = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, v));
	}
	ALBEDO = c;
}
"""
var look := "beauty"
var _look_opts := {}
var _look_saved := {}      # GeometryInstance3D -> material que estava antes da passada
var _look_sky = null       # cor do céu da cena, enquanto a passada deixa o fundo preto
var _depth_mat: ShaderMaterial
var _floor: MeshInstance3D


func _ready() -> void:
	_build_stage()
	_lines_mat = StandardMaterial3D.new()
	_lines_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_lines_mat.albedo_color = Color("#ffd166")
	_lines_mat.no_depth_test = true
	selection_box = MeshInstance3D.new()
	selection_box.mesh = ImmediateMesh.new()
	selection_box.material_override = _lines_mat
	selection_box.layers = GIZMO_LAYER
	add_child(selection_box)


func _build_stage() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#1e2127")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("#8a93a3")
	env.environment.ambient_light_energy = 0.55
	_env = env.environment
	add_child(env)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40, 40)
	floor_mesh.mesh = plane
	floor_mesh.material_override = mat(Color("#2f333a"))
	add_child(floor_mesh)
	_floor = floor_mesh
	# grade de 1 m para dar noção de escala
	var grid := MeshInstance3D.new()
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in range(-20, 21):
		im.surface_add_vertex(Vector3(i, 0.002, -20))
		im.surface_add_vertex(Vector3(i, 0.002, 20))
		im.surface_add_vertex(Vector3(-20, 0.002, i))
		im.surface_add_vertex(Vector3(20, 0.002, i))
	im.surface_end()
	grid.mesh = im
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.albedo_color = Color(1, 1, 1, 0.07)
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	grid.material_override = gm
	grid.name = "Grade"
	add_child(grid)
	_gizmo(grid)


func _gizmo(mi: MeshInstance3D) -> void:
	mi.layers = GIZMO_LAYER
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gizmos.append(mi)


static func mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.85
	return m


static func fov_for_lens(mm: float) -> float:
	return rad_to_deg(2.0 * atan(SENSOR_WIDTH_MM / (2.0 * max(mm, 1.0))))


## Reconstrói tudo a partir do take.
func build(take: Dictionary) -> void:
	for n in nodes.values():
		remove_child(n)   # sai já: o cenário antigo não divide nenhum quadro com o novo
		n.queue_free()
	nodes.clear()
	cams.clear()
	gizmos = gizmos.filter(func(g): return g.name == "Grade")
	var sky := Color.from_string(String(take.get("sky", DEFAULT_SKY)), Color(DEFAULT_SKY))
	if look == "beauty":
		_env.background_color = sky
	else:
		_look_sky = sky   # numa passada de guia o fundo continua preto; o céu volta no fim
	for el in take.get("elements", []):
		_create(el)
	set_hidden(hidden_ids)
	if look != "beauty":
		_apply_look()


func _create(el: Dictionary) -> void:
	var root := Node3D.new()
	root.name = el.get("title", "Objeto")
	add_child(root)
	nodes[el.id] = root
	root.set_meta("locked", el.get("locked", false))
	var color := Color(el.get("color", "#9aa5b1"))
	match el.kind:
		"camera":
			var cam := Camera3D.new()
			cam.keep_aspect = Camera3D.KEEP_WIDTH
			cam.near = 0.05
			root.add_child(cam)
			cams[el.id] = cam
			var body := _mesh(_box(Vector3(0.22, 0.16, 0.3)), Color("#4d9de0"))
			body.position.z = 0.15
			root.add_child(body)
			var lens := _mesh(_cone(), Color("#4d9de0"))
			lens.rotation_degrees.x = 90
			lens.position.z = -0.08
			root.add_child(lens)
			_gizmo(body)
			_gizmo(lens)
		"light":
			var light: Light3D
			match el.get("props", {}).get("type", "spot"):
				"sun":
					light = DirectionalLight3D.new()
				"point":
					light = OmniLight3D.new()
				_:
					light = SpotLight3D.new()
			light.shadow_enabled = true
			light.name = "Light"
			root.add_child(light)
			var bulb := _mesh(_sphere(0.09), color)
			var bm: StandardMaterial3D = bulb.material_override
			bm.emission_enabled = true
			bm.emission = color
			root.add_child(bulb)
			var dir := _mesh(_box(Vector3(0.02, 0.02, 0.35)), color)
			dir.position.z = -0.2
			root.add_child(dir)
			_gizmo(bulb)
			_gizmo(dir)
		"character":
			var body := _mesh(_capsule(0.22, 1.44), color)
			body.position.y = 0.72
			root.add_child(body)
			var head := _mesh(_sphere(0.14), Color("#f2cc8f"))
			head.position.y = 1.6
			root.add_child(head)
			var nose := _mesh(_box(Vector3(0.05, 0.05, 0.08)), Color("#f2cc8f"))
			nose.position = Vector3(0, 1.6, -0.15)
			root.add_child(nose)
		_:
			match el.get("shape", "box"):
				"glb":
					var inst := _load_glb(el.get("props", {}).get("path", ""), el.get("props", {}).get("node", ""))
					if inst:
						root.add_child(inst)
					else:
						root.add_child(_mesh(_box(Vector3.ONE * 0.5), Color("#d64545")))
				"parts":
					root.add_child(build_parts(el.get("props", {}).get("parts", [])))
				"sphere":
					var s := _mesh(_sphere(0.5), color)
					s.position.y = 0.5
					root.add_child(s)
				"cylinder":
					var cy := CylinderMesh.new()
					cy.top_radius = 0.4
					cy.bottom_radius = 0.4
					cy.height = 1.0
					var c := _mesh(cy, color)
					c.position.y = 0.5
					root.add_child(c)
				"plane":
					var w := _mesh(_box(Vector3(2, 2, 0.05)), color)
					w.position.y = 1.0
					root.add_child(w)
				_:
					var b := _mesh(_box(Vector3.ONE), color)
					b.position.y = 0.5
					root.add_child(b)
	apply_values(el, Anim.sample(el, [], 0.0))


## Carrega o .glb (com cache) e devolve uma cópia do objeto pedido, sem a transformação original
## (posição, rotação e escala ficam no elemento).
func _load_glb(path: String, node_name: String) -> Node3D:
	if path == "" or not FileAccess.file_exists(path):
		return null
	if not _glb_cache.has(path):
		var r := GltfLoader.load_file(ProjectSettings.globalize_path(path))
		if r.error != "":
			return null
		_glb_cache[path] = r.root
	var root: Node3D = _glb_cache[path]
	var src: Node = root.get_node_or_null(NodePath(node_name)) if node_name != "" else root
	if not src is Node3D:
		return null
	var copy: Node3D = src.duplicate()
	copy.transform = Transform3D.IDENTITY
	return copy


## Objeto montado com formas simples (o que a IA devolve e o que os exemplos usam).
## Cada parte: {"shape": box|sphere|cylinder|cone|capsule, "size": [x,y,z], "pos": [x,y,z],
## "rot": [x,y,z] em graus, "color": "#rrggbb", "glow": bool}. Tamanho 1 = 1 m em cada eixo.
static func build_parts(parts: Array) -> Node3D:
	var holder := Node3D.new()
	for p in parts:
		if not p is Dictionary:
			continue
		var m: Mesh
		match String(p.get("shape", "box")):
			"sphere":
				var s := SphereMesh.new()
				s.radius = 0.5
				s.height = 1.0
				s.radial_segments = 20
				s.rings = 10
				m = s
			"cylinder", "cone":
				var c := CylinderMesh.new()
				c.top_radius = 0.0 if p.shape == "cone" else 0.5
				c.bottom_radius = 0.5
				c.height = 1.0
				c.radial_segments = 20
				m = c
			"capsule":
				var c := CapsuleMesh.new()
				c.radius = 0.5
				c.height = 2.0
				m = c
			_:
				m = BoxMesh.new()
		var mi := MeshInstance3D.new()
		mi.mesh = m
		var col := Color.from_string(String(p.get("color", "#9aa5b1")), Color("#9aa5b1"))
		var material := mat(col)
		if p.get("glow", false):
			material.emission_enabled = true
			material.emission = col
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mi.material_override = material
		mi.position = Anim.v3(p.get("pos", [0, 0, 0]))
		mi.rotation_degrees = Anim.v3(p.get("rot", [0, 0, 0]))
		var size := Anim.v3(p.get("size", [1, 1, 1]))
		if p.get("shape", "") == "capsule":
			size.y *= 0.5
		mi.scale = size.max(Vector3.ONE * 0.001)
		holder.add_child(mi)
	return holder


func _mesh(m: Mesh, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat(c)
	return mi


func _box(s: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = s
	return b


func _sphere(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	return s


func _capsule(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = h
	return c


func _cone() -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = 0.0
	c.bottom_radius = 0.1
	c.height = 0.16
	return c


## Aplica valores (de keyframe ou base) e propriedades do elemento ao nó.
func apply_values(el: Dictionary, v: Dictionary) -> void:
	var n: Node3D = nodes.get(el.id)
	if n == null:
		return
	n.position = v.pos
	n.rotation_degrees = v.rot
	n.scale = v.scale if el.kind != "camera" and el.kind != "light" else Vector3.ONE
	var props: Dictionary = el.get("props", {})
	if el.kind == "camera":
		cams[el.id].fov = fov_for_lens(v.lens)
	elif el.kind == "light":
		var l: Light3D = n.get_node("Light")
		l.light_color = Color(el.get("color", "#ffffff"))
		l.light_energy = float(props.get("energy", 2.0))
		if l is OmniLight3D:
			l.omni_range = float(props.get("range", 8.0))
		elif l is SpotLight3D:
			l.spot_range = float(props.get("range", 10.0))
			l.spot_angle = float(props.get("angle", 35.0))


## Posiciona todos os elementos no tempo t, pelos keyframes do take.
func apply_time(take: Dictionary, t: float) -> void:
	var tracks := {}
	for trk in take.get("tracks", []):
		tracks[trk.elementId] = trk.keys
	for el in take.get("elements", []):
		apply_values(el, Anim.sample(el, tracks.get(el.id, []), t))


## Elementos escondidos na cena aberta: não aparecem na vista, na gravação nem nos guias, não fazem
## sombra, e uma luz escondida fica apagada. Vale também para o próximo build().
var hidden_ids: Array = []

func set_hidden(ids: Array) -> void:
	hidden_ids = ids
	for id in nodes:
		if not cams.has(id):
			nodes[id].visible = not ids.has(id)


## Mostra ou esconde os auxiliares. A caixa de seleção pode ficar à parte: de dentro da câmera
## os auxiliares somem, mas a caixa do objeto selecionado continua para dar para mexer nele.
func set_gizmos_visible(v: bool, selection := v) -> void:
	for g in gizmos:
		if is_instance_valid(g):
			g.visible = v
	selection_box.visible = selection


## Caixa amarela em volta do elemento selecionado.
func show_selection(element_id: String) -> void:
	var im: ImmediateMesh = selection_box.mesh
	im.clear_surfaces()
	var n: Node3D = nodes.get(element_id)
	if n == null:
		return
	var box := world_aabb(n)
	var p := box.position
	var s := box.size
	var c := []
	for i in 8:
		c.append(p + Vector3(s.x * (i & 1), s.y * ((i >> 1) & 1), s.z * ((i >> 2) & 1)))
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for e in [[0, 1], [2, 3], [4, 5], [6, 7], [0, 2], [1, 3], [4, 6], [5, 7], [0, 4], [1, 5], [2, 6], [3, 7]]:
		im.surface_add_vertex(c[e[0]])
		im.surface_add_vertex(c[e[1]])
	im.surface_end()


## Caixa do elemento no espaço dele mesmo: o tamanho que ele tem, sem a posição, a rotação e a
## escala que os keyframes dão. Com ela dá para saber onde o elemento aparece em qualquer instante.
func local_aabb(element_id: String) -> AABB:
	var n: Node3D = nodes.get(element_id)
	if n == null:
		return AABB()
	var inv := n.global_transform.affine_inverse()
	var box := AABB()
	var first := true
	var stack: Array = [n]
	while not stack.is_empty():
		var cur = stack.pop_back()
		if cur is VisualInstance3D and not cur is Light3D:
			var b: AABB = (inv * cur.global_transform) * cur.get_aabb()
			box = b if first else box.merge(b)
			first = false
		stack.append_array(cur.get_children())
	return box if not first else AABB(Vector3.ONE * -0.15, Vector3.ONE * 0.3)


## Troca a aparência de tudo para uma passada de guia, ou volta ao normal com "beauty".
## opts: para "depth", {"near", "far"} em metros, "to_linear" e "probe" (ver o shader);
## para "mask", {"colors": {id do elemento: Color}}.
func set_look(mode: String, opts := {}) -> void:
	for gi in _look_saved:
		if is_instance_valid(gi):
			gi.material_override = _look_saved[gi]
	_look_saved.clear()
	if _look_sky != null:
		_env.background_color = _look_sky
		_look_sky = null
	look = mode
	_look_opts = opts
	if mode != "beauty":
		_look_sky = _env.background_color
		_apply_look()


func _apply_look() -> void:
	_env.background_color = Color.BLACK
	for gi in _look_saved.keys():
		if not is_instance_valid(gi):
			_look_saved.erase(gi)
	if _depth_mat == null:
		var sh := Shader.new()
		sh.code = DEPTH_SHADER
		_depth_mat = ShaderMaterial.new()
		_depth_mat.shader = sh
	_depth_mat.set_shader_parameter("near_m", float(_look_opts.get("near", 0.5)))
	_depth_mat.set_shader_parameter("far_m", float(_look_opts.get("far", 100.0)))
	_depth_mat.set_shader_parameter("probe", float(_look_opts.get("probe", -1.0)))
	_depth_mat.set_shader_parameter("disparity", bool(_look_opts.get("disparity", false)))
	_depth_mat.set_shader_parameter("to_linear", bool(_look_opts.get("to_linear", false)))
	var colors: Dictionary = _look_opts.get("colors", {})
	_override(_floor, _depth_mat if look == "depth" else _flat(Color.BLACK))
	for id in nodes:
		if cams.has(id) or nodes[id].has_node("Light"):
			continue   # câmeras e luzes são auxiliares: já ficam escondidas na gravação
		var m: Material = _depth_mat if look == "depth" else _flat(colors.get(id, Color.BLACK))
		var stack: Array = [nodes[id]]
		while not stack.is_empty():
			var cur = stack.pop_back()
			if cur is GeometryInstance3D:
				_override(cur, m)
			stack.append_array(cur.get_children())


func _override(gi: GeometryInstance3D, m: Material) -> void:
	if not _look_saved.has(gi):
		_look_saved[gi] = gi.material_override
	gi.material_override = m


static func _flat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func world_aabb(n: Node3D) -> AABB:
	var box := AABB()
	var first := true
	var stack: Array = [n]
	while not stack.is_empty():
		var cur = stack.pop_back()
		if cur is VisualInstance3D and not cur is Light3D:
			var b: AABB = cur.global_transform * cur.get_aabb()
			box = b if first else box.merge(b)
			first = false
		stack.append_array(cur.get_children())
	if first:
		box = AABB(n.global_position - Vector3.ONE * 0.15, Vector3.ONE * 0.3)
	return box.grow(0.02)


## Elemento atingido por um raio (o mais próximo), ou "".
## Com include_gizmos=false, câmeras e luzes ficam de fora (de dentro da câmera elas não aparecem).
func pick(origin: Vector3, dir: Vector3, include_gizmos: bool, skip_id := "") -> String:
	var best := ""
	var best_d := INF
	for id in nodes:
		var n: Node3D = nodes[id]
		if id == skip_id or (not include_gizmos and (cams.has(id) or n.has_node("Light"))):
			continue
		if n.get_meta("locked", false) or hidden_ids.has(id):
			continue
		var hit = world_aabb(n).intersects_ray(origin, dir)
		if hit != null:
			var d: float = origin.distance_to(hit)
			if d < best_d:
				best_d = d
				best = id
	return best


## O raio passa pela caixa deste elemento? (mesmo com outro elemento na frente)
func hits(id: String, origin: Vector3, dir: Vector3) -> bool:
	var n: Node3D = nodes.get(id)
	return n != null and world_aabb(n).intersects_ray(origin, dir) != null


func _exit_tree() -> void:
	for r in _glb_cache.values():
		r.free()
	_glb_cache.clear()
