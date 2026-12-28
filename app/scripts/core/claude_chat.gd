class_name ClaudeChat
extends Node
## Conversa com o Claude que comanda o editor: manda o pedido para a API da Anthropic, executa as
## ferramentas que ele chamar e devolve os resultados, até ele terminar.
##
## A conversa só cresce: a API confere se o começo dela continua igual ao que já foi enviado. Por isso
## cada resposta volta exatamente como veio, em texto, sem passar pelo JSON do Godot (que troca 1 por 1.0).

const DEFS := "res://data/claude_tools.json"
const MAX_ROUNDS := 40          # idas e voltas por pedido
const MAX_TOKENS := 32000       # inclui o raciocínio, que é sempre ligado nesses modelos
const EXTRA := "Você está num painel de conversa dentro do próprio Cenaria. Responda no idioma da pessoa, curto e em texto simples, sem Markdown. Faça o que foi pedido e diga em poucas frases o que mudou; pergunte só quando a dúvida mudar o resultado."

signal said(text: String)                    # o Claude disse algo
signal acted(tool: String, ok: bool)         # usou uma ferramenta
signal ended(error: String)                  # terminou ("" se deu certo)

var api_base := "https://api.anthropic.com"
var handler: Callable                        # func(cmd, args) -> {"result"} ou {"error"}
var model := "claude-opus-5-6"
var busy := false
var usage := {"in": 0, "write": 0, "read": 0, "out": 0}
var _messages := PackedStringArray()         # cada mensagem já em JSON
var _http: HTTPRequest
var _stop := false
var _head := ""


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 600
	# sem use_threads: com ele, cancelar trava o app até a resposta chegar
	add_child(_http)


func clear() -> void:
	if busy:
		return
	_messages.clear()
	_head = ""
	usage = {"in": 0, "write": 0, "read": 0, "out": 0}


func is_empty() -> bool:
	return _messages.is_empty()


func stop() -> void:
	if busy:
		_stop = true
		_http.cancel_request()
		_http.request_completed.emit(HTTPRequest.RESULT_REQUEST_FAILED, 0, PackedStringArray(), PackedByteArray())


## Começo fixo do pedido: modelo, instruções e ferramentas não podem mudar no meio da conversa.
func _build_head() -> String:
	var defs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DEFS))
	var tools := []
	for t in defs.tools:
		tools.append({"name": t.name, "description": t.description, "input_schema": t.inputSchema})
	var head := {"model": model, "max_tokens": MAX_TOKENS, "cache_control": {"type": "ephemeral"},
		"system": String(defs.instructions) + "\n\n" + EXTRA, "tools": tools}
	return JSON.stringify(head).trim_suffix("}")


func send(text: String, key: String) -> void:
	if busy:
		return
	busy = true
	_stop = false
	if _head == "":
		_head = _build_head()
	_messages.append(JSON.stringify({"role": "user", "content": [{"type": "text", "text": text}]}))
	var before := _messages.size()
	var error := await _loop(key)
	if error != "" and _messages.size() == before:
		_messages.remove_at(before - 1)   # nada foi respondido: o pedido pode ser mandado de novo
	busy = false
	ended.emit(error)


func _loop(key: String) -> String:
	for i in MAX_ROUNDS:
		var res := await _post(key)
		if res.error != "":
			return res.error
		var reply: Dictionary = res.reply
		_count(reply.get("usage", {}))
		var reason := String(reply.get("stop_reason", ""))
		if reason == "refusal":
			return TranslationServer.translate("CHAT_REFUSED")
		_messages.append('{"role":"assistant","content":' + res.raw + "}")
		var calls := []
		for block in reply.content:
			if not block is Dictionary:
				continue
			if block.get("type", "") == "text" and String(block.get("text", "")).strip_edges() != "":
				said.emit(String(block.text).strip_edges())
			elif block.get("type", "") == "tool_use":
				calls.append(block)
		if calls.is_empty():
			return TranslationServer.translate("CHAT_CUT") if reason == "max_tokens" else ""
		# toda chamada precisa de resposta, mesmo a que não vai ser executada
		var results := []
		for c in calls:
			if _stop:
				results.append(_result(c.id, {"error": "A pessoa interrompeu."}))
			elif reason != "tool_use":
				results.append(_result(c.id, {"error": "A resposta foi cortada antes do fim. Nada foi executado."}))
			else:
				var input = c.get("input")
				var r: Dictionary = await handler.call(String(c.name), input if input is Dictionary else {})
				acted.emit(String(c.name), not r.has("error"))
				results.append(_result(c.id, r))
		_messages.append(JSON.stringify({"role": "user", "content": results}))
		if _stop:
			return TranslationServer.translate("CHAT_STOPPED")
	return TranslationServer.translate("CHAT_TOO_LONG")


static func _result(id: String, r: Dictionary) -> Dictionary:
	if r.has("error"):
		return {"type": "tool_result", "tool_use_id": id, "is_error": true, "content": String(r.error)}
	var v = r.get("result")
	if v is Dictionary and v.has("jpeg_base64"):
		return {"type": "tool_result", "tool_use_id": id, "content": [
			{"type": "image", "source": {"type": "base64", "media_type": "image/jpeg", "data": v.jpeg_base64}},
			{"type": "text", "text": "Cena %d, %.2f s, vista %s." % [v.cena, v.t, v.vista]}]}
	return {"type": "tool_result", "tool_use_id": id, "content": v if v is String else JSON.stringify(v)}


## Um pedido à API. Devolve {"error", "reply", "raw"}; raw é o texto exato de "content".
func _post(key: String) -> Dictionary:
	var body := _head + ',"messages":[' + ",".join(_messages) + "]}"
	var headers := PackedStringArray(["x-api-key: " + key, "anthropic-version: 2023-06-01", "content-type: application/json"])
	for attempt in 3:
		if _stop:
			return {"error": TranslationServer.translate("CHAT_STOPPED")}
		if _http.request(api_base + "/v1/messages", headers, HTTPClient.METHOD_POST, body) != OK:
			return {"error": TranslationServer.translate("AI_NO_CLAUDE")}
		var res: Array = await _http.request_completed
		if _stop:
			return {"error": TranslationServer.translate("CHAT_STOPPED")}
		if res[0] != HTTPRequest.RESULT_SUCCESS:
			return {"error": TranslationServer.translate("AI_NO_CLAUDE")}
		if res[1] in [429, 500, 502, 503, 529] and attempt < 2:
			await get_tree().create_timer(4.0 * (attempt + 1)).timeout   # ocupado: espera e tenta de novo
			continue
		var text: String = res[3].get_string_from_utf8()
		var parsed = JSON.parse_string(text)
		if res[1] == 401:
			return {"error": TranslationServer.translate("AI_BAD_KEY")}
		if res[1] != 200:
			var why := ""
			if parsed is Dictionary and parsed.get("error") is Dictionary:
				why = String(parsed.error.get("message", ""))
			return {"error": "%s (%d) %s" % [TranslationServer.translate("AI_CLAUDE_REFUSED"), res[1], why.left(400)]}
		var raw := raw_value(text, "content")
		if not parsed is Dictionary or not parsed.get("content") is Array or raw == "":
			return {"error": TranslationServer.translate("AI_BAD_ANSWER")}
		return {"error": "", "reply": parsed, "raw": raw}
	return {"error": TranslationServer.translate("AI_NO_CLAUDE")}


func _count(u) -> void:
	if not u is Dictionary:
		return
	for pair in [["in", "input_tokens"], ["write", "cache_creation_input_tokens"], ["read", "cache_read_input_tokens"], ["out", "output_tokens"]]:
		usage[pair[0]] += int(u[pair[1]]) if u.get(pair[1]) != null else 0


## Preço em US$ por milhão de tokens [entrada, saída], tabela de dez/2026.
const PRICES := {"claude-opus-5-6": [4.0, 20.0], "claude-sonnet-5-6": [2.0, 10.0]}


## Estimativa do gasto da conversa em US$, ou -1 se o preço do modelo não é conhecido.
func cost() -> float:
	if not PRICES.has(model):
		return -1.0
	var p: Array = PRICES[model]
	return (usage["in"] * p[0] + usage.write * p[0] * 1.25 + usage.read * p[0] * 0.05 + usage.out * p[1]) / 1000000.0


## O texto exato do valor de uma chave do primeiro nível de um objeto JSON, sem reescrever nada.
static func raw_value(json: String, key: String) -> String:
	var i := 0
	var n := json.length()
	var depth := 0
	var want := false       # a última chave de primeiro nível foi a procurada
	var expect_key := false
	while i < n:
		var ch := json[i]
		if ch == '"':
			var end := _string_end(json, i)
			if end < 0:
				return ""
			if depth == 1 and expect_key:
				want = JSON.parse_string(json.substr(i, end - i)) == key
				expect_key = false
			i = end
			continue
		if ch == "{" or ch == "[":
			depth += 1
			if depth == 1:
				expect_key = true
		elif ch == "}" or ch == "]":
			depth -= 1
		elif ch == "," and depth == 1:
			expect_key = true
		elif ch == ":" and depth == 1 and want:
			return _slice(json, i + 1)
		i += 1
	return ""


static func _slice(json: String, from: int) -> String:
	var depth := 0
	var i := from
	while i < json.length():
		var ch := json[i]
		if ch == '"':
			i = _string_end(json, i)
			if i < 0:
				return ""
			continue
		if ch == "{" or ch == "[":
			depth += 1
		elif ch == "}" or ch == "]":
			depth -= 1
			if depth < 0:
				return json.substr(from, i - from).strip_edges()
		elif ch == "," and depth == 0:
			return json.substr(from, i - from).strip_edges()
		i += 1
	return ""


## Posição logo depois da aspa que fecha a string começada em `from`, ou -1.
static func _string_end(json: String, from: int) -> int:
	var i := from + 1
	while true:
		var q := json.find('"', i)
		if q < 0:
			return -1
		var b := q - 1
		while b > from and json[b] == "\\":
			b -= 1
		if (q - 1 - b) % 2 == 0:
			return q + 1
		i = q + 1
	return -1
