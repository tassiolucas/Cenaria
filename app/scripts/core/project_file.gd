class_name ProjectFile
extends RefCounted
## Arquivo de projeto do Cenaria (.cenaria): um só arquivo, que pode ser copiado para qualquer pasta.
## Por dentro é um zip com project.json e, em assets/, os modelos .glb que o projeto usa.
## Também cuida das cópias automáticas do projeto em uso, feitas a cada abertura do app.

const EXT := "cenaria"
const DIR := "user://Projetos"
const BACKUP_DIR := "user://Projetos/Copias automaticas"
const REF_DIR := "user://referencias"
const REF_EXT := ["png", "jpg", "jpeg", "webp"]
const ASSET_DIR := "user://assets"
const ASSET_EXT := ["glb", "gltf"]
const KEEP_BACKUPS := 20


## Nome de arquivo seguro a partir do nome do projeto.
static func safe_name(name: String) -> String:
	var out := ""
	for ch in name.strip_edges():
		out += "-" if ch in "/\\:*?\"<>|\n\r\t" else ch
	out = out.strip_edges().trim_prefix(".").left(60)
	return out if out != "" else "Projeto"


## Nome só com letras sem acento, números e hífens: para pastas e arquivos que outros programas leem.
static func slug(name: String) -> String:
	var plain := {"á": "a", "à": "a", "â": "a", "ã": "a", "ä": "a", "é": "e", "è": "e", "ê": "e", "ë": "e", "í": "i", "ì": "i", "î": "i", "ï": "i",
		"ó": "o", "ò": "o", "ô": "o", "õ": "o", "ö": "o", "ú": "u", "ù": "u", "û": "u", "ü": "u", "ç": "c", "ñ": "n"}
	var out := ""
	for ch in name.strip_edges().to_lower():
		var c: String = plain.get(ch, ch)
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9"):
			out += c
		elif out != "" and not out.ends_with("-"):
			out += "-"
	out = out.left(40).trim_suffix("-")
	return out if out != "" else "projeto"


static func stamp_compact() -> String:
	var d := Time.get_datetime_dict_from_system()
	return "%04d-%02d-%02d_%02dh%02dm%02d" % [d.year, d.month, d.day, d.hour, d.minute, d.second]


static func stamp() -> String:
	var d := Time.get_datetime_dict_from_system()
	return "%04d-%02d-%02d %02dh%02d" % [d.year, d.month, d.day, d.hour, d.minute]


## Modelos importados que o projeto referencia (caminhos em user://assets).
static func asset_paths(data: Dictionary) -> Array:
	var out := []
	for s in data.get("scenes", []):
		for t in s.get("takes", []):
			for el in t.get("elements", []):
				var p := String(el.get("props", {}).get("path", ""))
				if p.begins_with(ASSET_DIR + "/") and not out.has(p):
					out.append(p)
	return out


## Imagens de referência anexadas às fichas dos elementos.
static func ref_paths(data: Dictionary) -> Array:
	var out := []
	for sheet in data.get("cast", {}).values():
		for name in sheet.get("refs", []):
			var p := REF_DIR + "/" + String(name).get_file()
			if not out.has(p):
				out.append(p)
	return out


## Grava o projeto num arquivo .cenaria. Devolve "" ou o erro.
static func pack(data: Dictionary, path: String) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var zip := ZIPPacker.new()
	if zip.open(path) != OK:
		return "não consegui criar o arquivo"
	zip.start_file("project.json")
	zip.write_file(JSON.stringify(data, "  ").to_utf8_buffer())
	zip.close_file()
	for p in asset_paths(data):
		if FileAccess.file_exists(p):
			zip.start_file("assets/" + p.get_file())
			zip.write_file(FileAccess.get_file_as_bytes(p))
			zip.close_file()
	for p in ref_paths(data):
		if FileAccess.file_exists(p):
			zip.start_file("referencias/" + p.get_file())
			zip.write_file(FileAccess.get_file_as_bytes(p))
			zip.close_file()
	zip.close()
	return ""


## Lê um .cenaria (ou um .json de projeto). Devolve {"error", "json"}; os modelos que vierem
## dentro do arquivo e ainda não existirem no aparelho são copiados para user://assets.
## Valida na entrada: só aceita nomes de arquivo simples e extensões de modelo conhecidas.
static func unpack(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"error": "arquivo não encontrado", "json": ""}
	if path.get_extension().to_lower() == "json":
		return {"error": "", "json": FileAccess.get_file_as_string(path)}
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		return {"error": "não é um arquivo de projeto do Cenaria", "json": ""}
	var files := zip.get_files()
	if not files.has("project.json"):
		zip.close()
		return {"error": "arquivo de projeto sem project.json", "json": ""}
	var text := zip.read_file("project.json").get_string_from_utf8()
	DirAccess.make_dir_recursive_absolute(ASSET_DIR)
	DirAccess.make_dir_recursive_absolute(REF_DIR)
	for f in files:
		var name := String(f).get_file()
		if String(f) == "referencias/" + name and not name.begins_with(".") and name.get_extension().to_lower() in REF_EXT:
			if not FileAccess.file_exists(REF_DIR + "/" + name):
				var ref := FileAccess.open(REF_DIR + "/" + name, FileAccess.WRITE)
				if ref != null:
					ref.store_buffer(zip.read_file(f))
					ref.close()
			continue
		if not String(f).begins_with("assets/") or String(f) != "assets/" + name or name.begins_with("."):
			continue
		if not name.get_extension().to_lower() in ASSET_EXT:
			continue
		var dest := ASSET_DIR + "/" + name
		if not FileAccess.file_exists(dest):
			var out := FileAccess.open(dest, FileAccess.WRITE)
			if out != null:
				out.store_buffer(zip.read_file(f))
				out.close()
	zip.close()
	return {"error": "", "json": text}


static func copy_file(from: String, to: String) -> bool:
	var bytes := FileAccess.get_file_as_bytes(from)
	if bytes.is_empty():
		return false
	var f := FileAccess.open(to, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(bytes)
	var ok := f.get_error() == OK
	f.close()
	return ok


## Copia um projeto vindo de fora (caminho ou content:// do Android) para a pasta Projetos, com um
## nome legível e sem gravar por cima de nada. Devolve {"error", "path"}.
static func import_file(source: String) -> Dictionary:
	var bytes := FileAccess.get_file_as_bytes(source)
	if bytes.is_empty():
		return {"error": "não consegui ler o arquivo", "path": ""}
	# zip começa com "PK"; um projeto em JSON, com "{"
	var ext := "json" if bytes[0] == "{".unicode_at(0) else EXT
	DirAccess.make_dir_recursive_absolute(DIR)
	var tmp := DIR + "/.importando." + ext
	if not copy_file(source, tmp):
		return {"error": "não consegui gravar o arquivo", "path": ""}
	var r := unpack(tmp)
	var data = JSON.parse_string(r.json) if r.error == "" else null
	if typeof(data) != TYPE_DICTIONARY:
		DirAccess.remove_absolute(tmp)
		return {"error": r.error if r.error != "" else "não é um arquivo de projeto do Cenaria", "path": ""}
	var base := "%s %s" % [safe_name(String(data.get("name", ""))), stamp()]
	var dest := "%s/%s.%s" % [DIR, base, ext]
	var n := 2
	while FileAccess.file_exists(dest):
		dest = "%s/%s (%d).%s" % [DIR, base, n, ext]
		n += 1
	if DirAccess.rename_absolute(tmp, dest) != OK:
		DirAccess.remove_absolute(tmp)
		return {"error": "não consegui gravar o arquivo", "path": ""}
	return {"error": "", "path": dest}


## Cópia automática do arquivo de trabalho, byte a byte (vale mesmo se o app não conseguir ler o projeto).
## Não repete se nada mudou desde a última; guarda as mais recentes. Devolve o caminho da cópia.
static func backup(working_path: String) -> String:
	if not FileAccess.file_exists(working_path):
		return ""
	var text := FileAccess.get_file_as_string(working_path)
	if text.strip_edges() == "":
		return ""
	DirAccess.make_dir_recursive_absolute(BACKUP_DIR)
	var old := _files(BACKUP_DIR, ["json"])
	if not old.is_empty() and FileAccess.get_file_as_string(old[0].path) == text:
		return old[0].path
	# nunca grava por cima de uma cópia que já existe
	var dest := "%s/auto %s.json" % [BACKUP_DIR, stamp()]
	var n := 2
	while FileAccess.file_exists(dest):
		dest = "%s/auto %s (%d).json" % [BACKUP_DIR, stamp(), n]
		n += 1
	var f := FileAccess.open(dest, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(text)
	f.close()
	old = _files(BACKUP_DIR, ["json"])
	for i in range(KEEP_BACKUPS, old.size()):
		DirAccess.remove_absolute(old[i].path)
	return dest


## Projetos salvos e cópias automáticas, do mais novo para o mais antigo: {path, name, modified, auto}.
static func list() -> Array:
	var out := _files(DIR, [EXT, "json"])
	for b in _files(BACKUP_DIR, ["json"]):
		b.auto = true
		out.append(b)
	out.sort_custom(func(a, b): return a.modified > b.modified)
	return out


static func _files(dir: String, exts: Array) -> Array:
	var out := []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for name in d.get_files():
		if name.get_extension().to_lower() in exts and not name.begins_with("."):
			var p := dir + "/" + name
			out.append({"path": p, "name": name.get_basename(), "modified": FileAccess.get_modified_time(p), "auto": false})
	out.sort_custom(func(a, b): return a.modified > b.modified if a.modified != b.modified else a.name > b.name)
	return out
