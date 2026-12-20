class_name GltfLoader
extends RefCounted
## Importa .glb/.gltf em tempo de execução, de forma genérica.
## Cada nó do arquivo vira um objeto com o título igual ao nome que tinha no Blender.

## Resultado: { "root": Node3D, "titles": PackedStringArray, "error": String }
static func load_file(path: String) -> Dictionary:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(path, state)
	if err != OK:
		return {"root": null, "titles": PackedStringArray(), "error": "falha ao ler %s (erro %d)" % [path.get_file(), err]}
	return _finish(doc, state, path.get_file().get_basename())


static func load_buffer(bytes: PackedByteArray, base_name: String) -> Dictionary:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_buffer(bytes, "", state)
	if err != OK:
		return {"root": null, "titles": PackedStringArray(), "error": "falha ao ler %s (erro %d)" % [base_name, err]}
	return _finish(doc, state, base_name)


static func _finish(doc: GLTFDocument, state: GLTFState, base_name: String) -> Dictionary:
	var root: Node = doc.generate_scene(state)
	if root == null:
		return {"root": null, "titles": PackedStringArray(), "error": "arquivo sem cena"}
	root.name = base_name
	var titles := PackedStringArray()
	for child in root.get_children():
		titles.append(String(child.name))
	return {"root": root, "titles": titles, "error": "", "has_skeleton": _has_skeleton(root)}


static func _has_skeleton(node: Node) -> bool:
	if node is Skeleton3D:
		return true
	for c in node.get_children():
		if _has_skeleton(c):
			return true
	return false
