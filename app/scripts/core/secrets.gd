class_name Secrets
extends RefCounted
## Chaves e senhas da pessoa. No iPad ficam no Keychain (pelo plugin nativo); onde ainda não há
## cofre (computador e Android), ficam em user://settings.cfg, só neste aparelho.
## Uma chave que estava no arquivo passa para o cofre na primeira leitura e sai do arquivo.

const SETTINGS := "user://settings.cfg"
const SECTION := "ai"

static var vault: Object = null   # em teste, um cofre de mentira


static func _vault() -> Object:
	if vault != null:
		return vault
	if Engine.has_singleton("CenariaVideo"):
		var v: Object = Engine.get_singleton("CenariaVideo")
		if v.has_method("secret_set"):
			return v
	return null


static func protected() -> bool:
	return _vault() != null


static func read(name: String) -> String:
	var v := _vault()
	var cfg := ConfigFile.new()
	var on_file := String(cfg.get_value(SECTION, name, "")) if cfg.load(SETTINGS) == OK else ""
	if v == null:
		return on_file
	if on_file != "":
		# só tira do arquivo depois de conferir que o cofre guardou
		if v.secret_set(name, on_file) == "" and v.secret_get(name) == on_file:
			cfg.erase_section_key(SECTION, name)
			cfg.save(SETTINGS)
		return on_file
	return v.secret_get(name)


## Guarda (ou apaga, com texto vazio). Devolve "" ou o erro.
static func write(name: String, value: String) -> String:
	var v := _vault()
	if v != null:
		return v.secret_set(name, value)
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value(SECTION, name, value)
	return "" if cfg.save(SETTINGS) == OK else "não consegui gravar"
