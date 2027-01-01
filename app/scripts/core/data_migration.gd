class_name DataMigration
extends RefCounted
## No Windows os dados passaram de %APPDATA%\Godot\app_userdata\Cenaria para %APPDATA%\Cenaria.
## Na abertura, o que ainda estiver na pasta antiga é movido para a nova. Nada é sobrescrito nem
## apagado: o que não puder ser movido (ou já existir no destino) continua onde estava.

const SKIP := ["logs", "shader_cache", "vulkan", "conector.json"]


static func run() -> void:
	if OS.get_name() != "Windows":
		return
	move(OS.get_data_dir().path_join("Godot/app_userdata/Cenaria"), OS.get_user_data_dir())


static func move(from: String, to: String) -> void:
	var dir := DirAccess.open(from)
	if dir == null or from.simplify_path() == to.simplify_path():
		return
	dir.include_hidden = true
	DirAccess.make_dir_recursive_absolute(to)
	for name in dir.get_directories():
		if name in SKIP:
			continue
		var target := to.path_join(name)
		if DirAccess.dir_exists_absolute(target) or DirAccess.rename_absolute(from.path_join(name), target) != OK:
			move(from.path_join(name), target)
	for name in dir.get_files():
		var target := to.path_join(name)
		if not name in SKIP and not FileAccess.file_exists(target):
			DirAccess.rename_absolute(from.path_join(name), target)
