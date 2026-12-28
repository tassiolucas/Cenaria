class_name ControlServer
extends Node
## Porta local de comandos: deixa um programa do mesmo computador (o conector do Claude Desktop)
## comandar o editor. Só existe quando a pessoa liga no menu.
##
## Segurança: escuta só em 127.0.0.1, numa porta sorteada, e cada pedido precisa da senha que o app
## sorteia ao ligar. Porta e senha ficam em user://conector.json, que só o usuário do computador lê;
## o arquivo some ao desligar.
##
## Protocolo: um JSON por linha. Pedido {"token", "id", "cmd", "args"};
## resposta {"id", "ok": true, "result"} ou {"id", "ok": false, "error"}. Um pedido por vez.

const INFO_PATH := "user://conector.json"
const MAX_REQUEST := 2 * 1024 * 1024
const MAX_CLIENTS := 4

signal activity(cmd: String)

var handler: Callable        # func(cmd: String, args: Dictionary) -> {"result"} ou {"error"} (pode ter await)
var token := ""
var _tcp: TCPServer
var _clients: Array = []     # [{"peer": StreamPeerTCP, "buf": PackedByteArray}]
var _busy := false


func running() -> bool:
	return _tcp != null


## Liga. Devolve "" ou o erro.
func start() -> String:
	if running():
		return ""
	var tcp := TCPServer.new()
	var port := 0
	for i in 20:
		var p := randi_range(20000, 60000)
		if tcp.listen(p, "127.0.0.1") == OK:
			port = p
			break
	if port == 0:
		return "nenhuma porta livre"
	token = Crypto.new().generate_random_bytes(24).hex_encode()
	var f := FileAccess.open(INFO_PATH, FileAccess.WRITE)
	if f == null:
		tcp.stop()
		return "não consegui gravar conector.json"
	f.store_string(JSON.stringify({"port": port, "token": token, "pid": OS.get_process_id()}))
	f.close()
	if OS.has_feature("linux") or OS.has_feature("macos"):
		FileAccess.set_unix_permissions(INFO_PATH, 0x180)   # 0600; no Windows a pasta do usuário já é só dele
	_tcp = tcp
	return ""


func stop() -> void:
	if _tcp == null:
		return
	for c in _clients:
		c.peer.disconnect_from_host()
	_clients.clear()
	_tcp.stop()
	_tcp = null
	# só apaga o arquivo se ele ainda for deste app (outro Cenaria aberto pode ter gravado o dele)
	var info = JSON.parse_string(FileAccess.get_file_as_string(INFO_PATH)) if FileAccess.file_exists(INFO_PATH) else null
	if info is Dictionary and info.get("token", "") == token:
		DirAccess.remove_absolute(INFO_PATH)
	token = ""


func _exit_tree() -> void:
	stop()


func _process(_delta: float) -> void:
	if _tcp == null:
		return
	while _tcp.is_connection_available():
		var peer := _tcp.take_connection()
		if _clients.size() >= MAX_CLIENTS:
			peer.disconnect_from_host()
		else:
			_clients.append({"peer": peer, "buf": PackedByteArray()})
	for c in _clients.duplicate():
		c.peer.poll()
		if c.peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_clients.erase(c)
			continue
		var n: int = c.peer.get_available_bytes()
		if n > 0:
			c.buf.append_array(c.peer.get_data(n)[1])
			if c.buf.size() > MAX_REQUEST:
				_drop(c)
				continue
		if _busy:
			continue
		var nl: int = c.buf.find(10)
		if nl >= 0:
			var line: String = c.buf.slice(0, nl).get_string_from_utf8()
			c.buf = c.buf.slice(nl + 1)
			_handle(c, line)


func _drop(c: Dictionary) -> void:
	c.peer.disconnect_from_host()
	_clients.erase(c)


func _handle(c: Dictionary, line: String) -> void:
	var req = JSON.parse_string(line)
	if not req is Dictionary or not req.get("token") is String or not _same(req.token, token):
		_drop(c)   # sem a senha não há conversa
		return
	var args = req.get("args", {})
	if not req.get("cmd") is String or not args is Dictionary:
		_send(c, {"id": req.get("id"), "ok": false, "error": "pedido fora do formato"})
		return
	_busy = true
	activity.emit(req.cmd)
	var r: Dictionary = await handler.call(req.cmd, args)
	_busy = false
	if r.has("error"):
		_send(c, {"id": req.get("id"), "ok": false, "error": String(r.error)})
	else:
		_send(c, {"id": req.get("id"), "ok": true, "result": r.get("result")})


func _send(c: Dictionary, msg: Dictionary) -> void:
	if c.peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		c.peer.put_data((JSON.stringify(msg) + "\n").to_utf8_buffer())


static func _same(a: String, b: String) -> bool:
	return b != "" and a.sha256_text() == b.sha256_text()
