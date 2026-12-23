"""Serviço de IA do Cenaria: recebe um pedido em texto, pede a um modelo (Claude ou OpenAI, com o token
de quem pediu) um script de Blender, roda o Blender sem interface e devolve o objeto em .glb.

  POST /v1/generate   {"prompt", "provider": "claude"|"openai"|"demo", "model"?}
       cabeçalhos: Authorization: Bearer <CENARIA_KEY>, X-Provider-Key: <token do provedor>
  GET  /v1/jobs/{id}            -> {"status": "queued"|"running"|"done"|"error", "step", "error"}
  GET  /v1/jobs/{id}/model.glb  -> o arquivo

O token do provedor fica só na memória durante o pedido; não é gravado nem escrito em log."""
import json
import os
import re
import subprocess
import sys
import tempfile
import threading
import urllib.error
import urllib.request
import uuid
from pathlib import Path

from fastapi import FastAPI, Header, HTTPException
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field

ACCESS_KEY = os.environ.get("CENARIA_KEY", "")
DATA = Path(os.environ.get("CENARIA_DATA", tempfile.gettempdir())) / "cenaria-jobs"
BLENDER_TIMEOUT = int(os.environ.get("CENARIA_BLENDER_TIMEOUT", "120"))
DEFAULT_MODELS = {"claude": "claude-sonnet-5-6", "openai": "gpt-5"}
HERE = Path(__file__).parent

SYSTEM = """Você escreve scripts Python para o Blender (módulo bpy) que constroem UM objeto 3D para previs de cinema.
Regras:
- Responda só com o código Python, sem explicação e sem cercas de markdown.
- A cena começa vazia. Crie o objeto com primitivas (bpy.ops.mesh.primitive_*), modificadores e bmesh.
- Estilo: low-poly estilizado, cores chapadas. Cada parte com material Principled BSDF e cor base definida.
- Medidas reais em metros. A base do objeto fica em z = 0 e o centro em x = y = 0.
- Dê nomes claros em português a cada parte (obj.name). No fim, junte as partes num só objeto
  (bpy.ops.object.join) e dê a ele o nome do que foi pedido.
- Pode importar apenas: bpy, bmesh, math, mathutils, random.
- Não leia nem grave arquivos, não acesse rede, não exporte nada: a exportação é feita depois."""

# Barreira simples contra scripts que saiam do combinado; o isolamento de verdade é o contêiner
# (usuário sem privilégios, disco só de leitura, sem capacidades).
FORBIDDEN = re.compile(r"\b(os|sys|subprocess|socket|shutil|pathlib|ctypes|importlib)\s*\.|__import__|\bopen\s*\(|\beval\s*\(|\bexec\s*\(")
ALLOWED_IMPORTS = {"bpy", "bmesh", "math", "mathutils", "random"}

DEMO_SCRIPT = """
import bpy
def parte(nome, tam, pos, cor):
    bpy.ops.mesh.primitive_cube_add(size=1, location=pos)
    o = bpy.context.active_object
    o.scale = tam
    o.name = nome
    m = bpy.data.materials.new(nome)
    m.use_nodes = True
    m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = cor
    o.data.materials.append(m)
    return o
madeira = (0.55, 0.35, 0.2, 1)
partes = [parte("Assento", (0.45, 0.45, 0.05), (0, 0, 0.45), madeira),
          parte("Encosto", (0.45, 0.05, 0.5), (0, 0.2, 0.72), (0.75, 0.25, 0.2, 1))]
for i, (x, y) in enumerate([(-0.2, -0.2), (0.2, -0.2), (-0.2, 0.2), (0.2, 0.2)]):
    partes.append(parte("Perna %d" % (i + 1), (0.05, 0.05, 0.45), (x, y, 0.225), madeira))
bpy.ops.object.select_all(action="DESELECT")
for p in partes:
    p.select_set(True)
bpy.context.view_layer.objects.active = partes[0]
bpy.ops.object.join()
bpy.context.active_object.name = "Cadeira"
"""

app = FastAPI(title="Cenaria IA")
jobs: dict[str, dict] = {}


class GenerateRequest(BaseModel):
    prompt: str = Field(min_length=2, max_length=2000)
    provider: str = "claude"
    model: str = ""


def check_access(authorization: str) -> None:
    if not ACCESS_KEY:
        raise HTTPException(503, "servidor sem CENARIA_KEY configurada")
    if authorization != f"Bearer {ACCESS_KEY}":
        raise HTTPException(401, "chave de acesso do servidor inválida")


def http_json(url: str, headers: dict, body: dict) -> dict:
    req = urllib.request.Request(url, data=json.dumps(body).encode(), headers={"Content-Type": "application/json", **headers})
    try:
        with urllib.request.urlopen(req, timeout=180) as r:
            return json.loads(r.read())
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors="replace")[:300]
        if e.code in (401, 403):
            raise RuntimeError("o provedor de IA recusou o token (confira o token e o provedor)") from None
        raise RuntimeError(f"o provedor de IA respondeu {e.code}: {detail}") from None


def ask_model(provider: str, model: str, key: str, messages: list[dict]) -> str:
    if provider == "claude":
        r = http_json("https://api.anthropic.com/v1/messages",
                      {"x-api-key": key, "anthropic-version": "2023-06-01"},
                      {"model": model, "max_tokens": 4000, "system": SYSTEM, "messages": messages})
        return "".join(b.get("text", "") for b in r.get("content", []))
    r = http_json("https://api.openai.com/v1/chat/completions", {"Authorization": f"Bearer {key}"},
                  {"model": model, "messages": [{"role": "system", "content": SYSTEM}, *messages]})
    return r["choices"][0]["message"]["content"]


def clean_script(text: str) -> str:
    m = re.search(r"```(?:python)?\n(.*?)```", text, re.S)
    return (m.group(1) if m else text).strip()


def check_script(script: str) -> str:
    """Devolve "" se o script pode rodar, ou o motivo da recusa."""
    for m in re.finditer(r"^\s*(?:import|from)\s+([A-Za-z_][\w]*)", script, re.M):
        if m.group(1) not in ALLOWED_IMPORTS:
            return f"import não permitido: {m.group(1)}"
    bad = FORBIDDEN.search(script)
    return f"uso não permitido: {bad.group(0)}" if bad else ""


def run_blender(script: str, out: Path) -> str:
    """Roda o script num processo separado. Devolve "" ou o erro (resumido)."""
    src = out.with_suffix(".py")
    src.write_text(script, encoding="utf-8")
    try:
        p = subprocess.run([sys.executable, str(HERE / "runner.py"), str(src), str(out)],
                           capture_output=True, text=True, timeout=BLENDER_TIMEOUT, cwd=out.parent, env={"PATH": os.environ.get("PATH", "")})
    except subprocess.TimeoutExpired:
        return "o Blender passou do tempo limite"
    if p.returncode != 0 or not out.exists():
        lines = [l for l in (p.stderr or p.stdout).strip().splitlines() if l.strip()]
        return "\n".join(lines[-6:]) or "o Blender falhou sem mensagem"
    return ""


def work(job_id: str, req: GenerateRequest, key: str) -> None:
    job = jobs[job_id]
    out = DATA / f"{job_id}.glb"
    try:
        job["status"] = "running"
        if req.provider == "demo":
            job["step"] = "blender"
            err = run_blender(DEMO_SCRIPT, out)
            if err:
                raise RuntimeError(err)
        else:
            model = req.model or DEFAULT_MODELS[req.provider]
            messages = [{"role": "user", "content": f"Objeto pedido: {req.prompt}"}]
            err = ""
            for attempt in range(3):
                job["step"] = "ia" if attempt == 0 else f"ia (correção {attempt})"
                script = clean_script(ask_model(req.provider, model, key, messages))
                err = check_script(script)
                if not err:
                    job["step"] = "blender"
                    err = run_blender(script, out)
                if not err:
                    break
                messages += [{"role": "assistant", "content": script},
                             {"role": "user", "content": f"O script falhou:\n{err}\nCorrija e mande o script completo de novo."}]
            if err:
                raise RuntimeError(f"não consegui gerar o objeto depois de 3 tentativas: {err}")
        job["status"] = "done"
    except Exception as e:  # noqa: BLE001 - o erro vai para o app como mensagem
        job["status"] = "error"
        job["error"] = str(e)[:500]


@app.get("/v1/health")
def health():
    return {"ok": True, "providers": ["claude", "openai", "demo"]}


@app.post("/v1/generate")
def generate(req: GenerateRequest, authorization: str = Header(""), x_provider_key: str = Header("")):
    check_access(authorization)
    if req.provider not in ("claude", "openai", "demo"):
        raise HTTPException(400, "provedor desconhecido")
    if req.provider != "demo" and not x_provider_key:
        raise HTTPException(400, "falta o token do provedor de IA")
    DATA.mkdir(parents=True, exist_ok=True)
    job_id = uuid.uuid4().hex
    jobs[job_id] = {"status": "queued", "step": "", "error": ""}
    threading.Thread(target=work, args=(job_id, req, x_provider_key), daemon=True).start()
    return {"job_id": job_id}


@app.get("/v1/jobs/{job_id}")
def job_status(job_id: str, authorization: str = Header("")):
    check_access(authorization)
    if job_id not in jobs:
        raise HTTPException(404, "pedido não encontrado")
    return jobs[job_id]


@app.get("/v1/jobs/{job_id}/model.glb")
def job_file(job_id: str, authorization: str = Header("")):
    check_access(authorization)
    if jobs.get(job_id, {}).get("status") != "done":
        raise HTTPException(404, "modelo ainda não está pronto")
    return FileResponse(DATA / f"{job_id}.glb", media_type="model/gltf-binary")
