#!/usr/bin/env python3
"""Assinatura de distribuição do Cenaria pela API do App Store Connect (roda no CI).

  create-cert --key KEY.pem --out-cert CERT.pem   cria um certificado Apple Distribution a partir de uma chave nova
  profile --cert CERT.pem --out PROFILE            garante o perfil App Store "Cenaria App Store CI" para app.cenaria

Lê ASC_KEY_ID, ASC_ISSUER_ID e ASC_KEY_P8 do ambiente. Nunca imprime segredos.
"""
import argparse, base64, json, os, subprocess, sys, time, urllib.error, urllib.request

import jwt  # pyjwt[crypto]

API = "https://api.appstoreconnect.apple.com/v1"
BUNDLE_ID = "app.cenaria"
PROFILE_NAME = "Cenaria App Store CI"


def p8_key():
    """Aceita o .p8 colado de qualquer jeito (linha única, espaços, CRLF) e devolve um PEM válido."""
    raw = os.environ["ASC_KEY_P8"].replace("\\n", "\n")
    body = raw
    for marker in ("-----BEGIN PRIVATE KEY-----", "-----END PRIVATE KEY-----"):
        body = body.replace(marker, "")
    body = "".join(body.split())
    lines = [body[i:i + 64] for i in range(0, len(body), 64)]
    return "-----BEGIN PRIVATE KEY-----\n" + "\n".join(lines) + "\n-----END PRIVATE KEY-----\n"


def key_id():
    """Aceita o Key ID como veio: 'AuthKey_ABC123DEFG.p8', minúsculas, espaços."""
    import re
    raw = os.environ["ASC_KEY_ID"].strip()
    m = re.search(r"([A-Za-z0-9]{10})", raw.replace("AuthKey_", "").replace(".p8", ""))
    return (m.group(1) if m else raw).upper()


INDIVIDUAL = False  # chave individual (Users and Access > Individual Keys) usa sub=user em vez de iss


def token():
    now = int(time.time())
    claims = {"iat": now - 30, "exp": now + 900, "aud": "appstoreconnect-v1"}
    if INDIVIDUAL:
        claims["sub"] = "user"
    else:
        claims["iss"] = os.environ["ASC_ISSUER_ID"].strip()
    return jwt.encode(claims, p8_key(), algorithm="ES256",
                      headers={"kid": key_id(), "typ": "JWT"})


def diagnose():
    import re
    raw = os.environ.get("ASC_KEY_ID", "")
    kid = key_id()
    print("Key ID bruto: %d caracteres, começa com AuthKey: %s, tem minúsculas: %s, tem espaço: %s" % (
        len(raw), raw.strip().startswith("AuthKey"), any(c.islower() for c in raw), any(c.isspace() for c in raw.strip())))
    iss = os.environ.get("ASC_ISSUER_ID", "").strip()
    pem = p8_key()
    print("diagnóstico (sem valores): key_id com 10 caracteres alfanuméricos:", bool(re.fullmatch(r"[A-Z0-9]{10}", kid)),
          "| issuer em formato UUID:", bool(re.fullmatch(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", iss)),
          "| p8 com", len(pem), "caracteres")


def api(method, path, body=None):
    req = urllib.request.Request(API + path if path.startswith("/") else path, method=method,
                                 data=json.dumps(body).encode() if body is not None else None)
    req.add_header("Authorization", "Bearer " + token())
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        global INDIVIDUAL
        if e.code == 401 and not INDIVIDUAL:
            diagnose()
            print("401 com chave de equipe; tentando como chave individual")
            INDIVIDUAL = True
            return api(method, path, body)
        detail = e.read().decode(errors="replace")
        try:
            errs = json.loads(detail).get("errors", [])
            detail = "; ".join(f"{x.get('title')}: {x.get('detail')}" for x in errs) or detail
        except ValueError:
            pass
        sys.exit(f"API {method} {path.split('?')[0]} -> {e.code}: {detail}")


def openssl(*args, inp=None):
    return subprocess.run(["openssl", *args], input=inp, capture_output=True, check=True).stdout


def write_cert(der, out_cert):
    pem = openssl("x509", "-inform", "DER", "-outform", "PEM", inp=der)
    with open(out_cert, "wb") as f:
        f.write(pem)


def create_cert(key_path, out_cert):
    # Reaproveita um certificado já emitido para esta mesma chave (rodada anterior interrompida).
    mine = openssl("pkey", "-in", key_path, "-pubout")
    for c in api("GET", "/certificates?limit=200&filter[certificateType]=DISTRIBUTION")["data"]:
        der = base64.b64decode(c["attributes"].get("certificateContent") or "")
        if der and openssl("x509", "-inform", "DER", "-noout", "-pubkey", inp=der) == mine:
            write_cert(der, out_cert)
            print("certificado Apple Distribution desta chave reaproveitado:", c["id"])
            return
    csr = openssl("req", "-new", "-key", key_path, "-subj", "/CN=Cenaria CI/O=Cenaria", "-outform", "PEM")
    body = b"".join(l for l in csr.splitlines() if not l.startswith(b"-----")).decode()
    res = api("POST", "/certificates", {"data": {"type": "certificates",
              "attributes": {"csrContent": body, "certificateType": "DISTRIBUTION"}}})
    write_cert(base64.b64decode(res["data"]["attributes"]["certificateContent"]), out_cert)
    print("certificado Apple Distribution criado:", res["data"]["id"])


def cert_id_for(cert_path):
    serial = openssl("x509", "-in", cert_path, "-noout", "-serial").decode().strip().split("=")[1].upper().lstrip("0")
    certs = api("GET", "/certificates?limit=200&filter[certificateType]=DISTRIBUTION")["data"]
    for c in certs:
        if c["attributes"].get("serialNumber", "").upper().lstrip("0") == serial:
            return c["id"]
    sys.exit("o certificado do Cenaria não está mais na conta (foi revogado?): apague a branch 'assinatura' e rode de novo")


def bundle_id():
    for b in api("GET", f"/bundleIds?limit=200&filter[identifier]={BUNDLE_ID}")["data"]:
        if b["attributes"]["identifier"] == BUNDLE_ID:
            return b["id"]
    sys.exit(f"Bundle ID {BUNDLE_ID} não registrado no portal de desenvolvedor")


def ensure_profile(cert_path, out):
    cid = cert_id_for(cert_path)
    bid = bundle_id()
    q = urllib.parse.quote(PROFILE_NAME)
    for p in api("GET", f"/profiles?limit=200&filter[name]={q}&include=certificates,bundleId")["data"]:
        rel_certs = [c["id"] for c in p["relationships"]["certificates"].get("data", []) or []]
        rel_bundle = (p["relationships"]["bundleId"].get("data") or {}).get("id")
        if p["attributes"]["profileState"] == "ACTIVE" and cid in rel_certs and rel_bundle == bid:
            content = p["attributes"]["profileContent"]
            break
        api("DELETE", f"/profiles/{p['id']}")
    else:
        res = api("POST", "/profiles", {"data": {"type": "profiles",
                  "attributes": {"name": PROFILE_NAME, "profileType": "IOS_APP_STORE"},
                  "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bid}},
                                    "certificates": {"data": [{"type": "certificates", "id": cid}]}}}})
        content = res["data"]["attributes"]["profileContent"]
        print("perfil criado:", PROFILE_NAME)
    with open(out, "wb") as f:
        f.write(base64.b64decode(content))
    print("perfil pronto:", PROFILE_NAME)


import urllib.parse  # noqa: E402

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("create-cert"); c.add_argument("--key", required=True); c.add_argument("--out-cert", required=True)
    p = sub.add_parser("profile"); p.add_argument("--cert", required=True); p.add_argument("--out", required=True)
    w = sub.add_parser("write-p8"); w.add_argument("--out", required=True)
    sub.add_parser("key-id")
    sub.add_parser("check")
    r = sub.add_parser("revoke"); r.add_argument("--id", required=True)
    a = ap.parse_args()
    if a.cmd == "check":
        diagnose()
        apps = api("GET", "/apps?limit=200")["data"]
        ids = [x["attributes"]["bundleId"] for x in apps]
        print("CHAVE OK: a Apple aceitou a chave;", len(apps), "app(s) na conta; app.cenaria presente:", BUNDLE_ID in ids)
        sys.exit(0)
    if a.cmd == "revoke":
        c = api("GET", f"/certificates/{a.id}")["data"]["attributes"]
        print("revogando", a.id, c.get("name"), c.get("certificateType"), "expira", c.get("expirationDate"))
        api("DELETE", f"/certificates/{a.id}")
        print("revogado")
        sys.exit(0)
    if a.cmd == "key-id":
        print(key_id())
        sys.exit(0)
    if a.cmd == "write-p8":
        fd = os.open(a.out, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as f:
            f.write(p8_key())
        sys.exit(0)
    if a.cmd == "create-cert":
        create_cert(a.key, a.out_cert)
    else:
        ensure_profile(a.cert, a.out)
