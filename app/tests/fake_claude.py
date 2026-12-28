"""API da Anthropic de mentira para testar o chat. Imita as regras que mais quebram: chave, conversa
que só cresce (compara os bytes), toda ferramenta respondida, e as formas de resposta (raciocínio
primeiro, várias ferramentas, sobrecarga). Uso: fake_claude.py <porta>"""
import json, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

THINK = {"type": "thinking", "thinking": "", "signature": "a\\\"b/ç+=="}
state = {"n": 0, "head": None, "msgs": "", "raws": {}, "busy": True}

def bad(why):
    print("API FALHA:", why, flush=True)
    return 400, {"type": "error", "error": {"type": "invalid_request_error", "message": why}}

def json_prefix(raw): return raw.split(',"messages":[', 1)[1][:-2]

def tool(i, name, args): return {"type": "tool_use", "id": "toolu_%s" % i, "name": name, "input": args}

def reply(req, raw):
    msgs = req["messages"]
    if req["model"] != "claude-opus-5-6" or "thinking" in req or "tool_choice" in req or "temperature" in req: return bad("parâmetro")
    if len(req["tools"]) != 14 or any(set(t) != {"name", "description", "input_schema"} for t in req["tools"]): return bad("ferramentas")
    head, body = raw.split(',"messages":[', 1)
    if state["head"] not in (None, head) and len(msgs) > 1: return bad("mudou o começo do pedido")
    if len(msgs) == 1: state["raws"] = {}
    kept = 0
    for prefix, r in state["raws"].items():
        if body.startswith(prefix):
            if not body.startswith(prefix + ',{"role":"assistant","content":' + r + "}"): return bad("a resposta anterior voltou diferente")
            kept += 1
    if kept != sum(m["role"] == "assistant" for m in msgs): return bad("mudou algo antes de uma resposta")
    state["head"], state["msgs"] = head, body[:-2]
    for a, b in zip(msgs, msgs[1:] + [None]):
        if a["role"] != "assistant": continue
        want = {c["id"] for c in a["content"] if c["type"] == "tool_use"}
        got = {c["tool_use_id"] for c in b["content"] if c["type"] == "tool_result"} if b else set()
        if want != got: return bad("ferramenta sem resposta")
    last = msgs[-1]["content"]
    text = next((c["text"] for c in last if c["type"] == "text"), "")
    res = [c for c in last if c["type"] == "tool_result"]
    if text == "lento": time.sleep(20)
    if text == "recusa": return 200, "refusal", []
    if text == "boia": return 200, "tool_use", [THINK, {"type": "text", "text": "Vou olhar a cena."}, tool(1, "ver_projeto", {}), tool(2, "ver_imagem", {"vista": "camera", "t": 1})]
    if res and res[0]["tool_use_id"] == "toolu_1":
        if json.loads(res[0]["content"])["scenes"][0]["cena"] != 1: return bad("projeto")
        if res[1]["content"][0]["source"]["media_type"] != "image/jpeg" or len(res[1]["content"][0]["source"]["data"]) < 8000: return bad("imagem")
        return 200, "tool_use", [THINK, tool(3, "criar_objeto", {"title": "Boia", "pos": [2, 0, -6], "parts": [
            {"shape": "cylinder", "size": [0.8, 0.4, 0.8], "pos": [0, 0.2, 0], "color": "#e04030"}, {"shape": "cone", "size": [0.5, 0.9, 0.5], "pos": [0, 0.8, 0], "color": "#ffffff"}]}),
            tool(4, "apagar_elemento", {"id": "nao-existe"})]
    if res and res[0]["tool_use_id"] == "toolu_3":
        if res[0].get("is_error") or not res[1].get("is_error"): return bad("resultados trocados")
        return 200, "end_turn", [THINK, {"type": "text", "text": "Pronto: criei uma boia \"vermelha\" à direita do píer. {ok}, [fim]"}]
    if text == "corta": return 200, "max_tokens", [tool(9, "apagar_cena", {"cena": 1})]
    if res: return 200, "end_turn", [{"type": "text", "text": "Certo, não executei."}]
    return 200, "end_turn", [{"type": "text", "text": "Entendi."}]

class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_POST(self):
        raw = self.rfile.read(int(self.headers["content-length"])).decode()
        if self.headers["x-api-key"] != "chave-boa": code, out = 401, {"type": "error", "error": {"type": "authentication_error", "message": "invalid x-api-key"}}
        elif state["busy"]:   # a primeira vez está sobrecarregada: o app espera e tenta de novo
            state["busy"] = False; code, out = 529, {"type": "error", "error": {"type": "overloaded_error", "message": "Overloaded"}}
        else:
            r = reply(json.loads(raw), raw)
            code, out = r[0], r[1]
            if len(r) == 3:
                content = json.dumps(r[2], ensure_ascii=False, separators=(", ", ": "))
                if r[2] and "lento" not in raw[-60:]: state["raws"][json_prefix(raw)] = content
                out = '{"id":"msg_1","type":"message","role":"assistant","model":"x","content": %s ,"stop_reason":"%s","usage":{"input_tokens":1200,"cache_creation_input_tokens":4000,"cache_read_input_tokens":0,"output_tokens":700}}' % (content, r[1])
        data = (out if isinstance(out, str) else json.dumps(out)).encode()
        try:
            self.send_response(code); self.send_header("content-type", "application/json"); self.send_header("content-length", str(len(data))); self.end_headers(); self.wfile.write(data)
        except (BrokenPipeError, ConnectionResetError): pass

ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
