"""pytest server/test_app.py — sem rede: valida a checagem de scripts e o fluxo demo de ponta a ponta."""
import os
import time

os.environ["CENARIA_KEY"] = "teste"
from fastapi.testclient import TestClient  # noqa: E402

import app as srv  # noqa: E402

client = TestClient(srv.app)
AUTH = {"Authorization": "Bearer teste"}


def test_recusa_sem_chave():
    assert client.post("/v1/generate", json={"prompt": "cadeira", "provider": "demo"}).status_code == 401


def test_exige_token_do_provedor():
    assert client.post("/v1/generate", json={"prompt": "cadeira", "provider": "claude"}, headers=AUTH).status_code == 400


def test_checagem_de_script():
    assert srv.check_script("import bpy\nimport math\nbpy.ops.mesh.primitive_cube_add()") == ""
    assert "os" in srv.check_script("import os\nos.remove('x')")
    assert srv.check_script("import bpy\nopen('/etc/passwd')") != ""
    assert srv.check_script("import bpy\n__import__('socket')") != ""
    assert srv.check_script("import bpy\n# os pés da cadeira\npos = (0, 0, 0)") == ""
    assert srv.clean_script("```python\nimport bpy\n```") == "import bpy"


def test_demo_gera_glb():
    job = client.post("/v1/generate", json={"prompt": "cadeira", "provider": "demo"}, headers=AUTH).json()["job_id"]
    for _ in range(120):
        st = client.get(f"/v1/jobs/{job}", headers=AUTH).json()
        if st["status"] in ("done", "error"):
            break
        time.sleep(0.5)
    assert st["status"] == "done", st
    data = client.get(f"/v1/jobs/{job}/model.glb", headers=AUTH).content
    assert data[:4] == b"glTF" and len(data) > 1000
