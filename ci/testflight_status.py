#!/usr/bin/env python3
"""Estado dos últimos builds no TestFlight. Só lê. O log é público: não imprime e-mails nem segredos."""
import apple_signing as a

app = a.api("GET", "/apps?filter[bundleId]=%s&fields[apps]=bundleId" % a.BUNDLE_ID)["data"][0]["id"]
res = a.api("GET", "/builds?filter[app]=%s&sort=-uploadedDate&limit=6&include=buildBetaDetail,preReleaseVersion" % app)
inc = {(i["type"], i["id"]): i["attributes"] for i in res.get("included", [])}
for b in res["data"]:
    at, rel = b["attributes"], b["relationships"]
    beta = inc.get(("buildBetaDetails", (rel["buildBetaDetail"].get("data") or {}).get("id")), {})
    ver = inc.get(("preReleaseVersions", (rel["preReleaseVersion"].get("data") or {}).get("id")), {})
    print("build", at["version"], "versao", ver.get("version"), "|", at["processingState"], "| interno:", beta.get("internalBuildState"),
          "| expirado:", at["expired"], "| criptografia:", at.get("usesNonExemptEncryption"), "| min iOS:", at.get("minOsVersion"), "| enviado", at["uploadedDate"])
for g in a.api("GET", "/betaGroups?filter[app]=%s&limit=20" % app)["data"]:
    at = g["attributes"]
    n = a.api("GET", "/betaGroups/%s/relationships/betaTesters?limit=200" % g["id"])["data"]
    print("grupo", "interno" if at["isInternalGroup"] else "externo", "| todos os builds:", at.get("hasAccessToAllBuilds"), "| testadores:", len(n))
