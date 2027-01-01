#!/usr/bin/env node
// Conector do Cenaria para o Claude Desktop: um servidor MCP local (stdio) sem dependências.
// Cada ferramenta vira um pedido à porta local do app (127.0.0.1), com a senha que o app gravou em
// conector.json. Nada sai do computador por aqui.
"use strict";
const fs = require("fs");
const net = require("net");
const os = require("os");
const path = require("path");
const readline = require("readline");

const VERSION = require("../manifest.json").version;
const PROTOCOLS = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"];
const TIMEOUT_MS = 60000;

function infoPath() {
  if (process.env.CENARIA_CONECTOR) return process.env.CENARIA_CONECTOR;
  const base = process.platform === "win32" ? process.env.APPDATA || path.join(os.homedir(), "AppData", "Roaming")
    : process.platform === "darwin" ? path.join(os.homedir(), "Library", "Application Support")
    : process.env.XDG_DATA_HOME || path.join(os.homedir(), ".local", "share");
  const old = path.join(base, process.platform === "linux" ? "godot" : "Godot", "app_userdata", "Cenaria", "conector.json");
  // no Windows o app usa %APPDATA%\Cenaria; versões anteriores usavam a pasta antiga
  const current = path.join(base, "Cenaria", "conector.json");
  return process.platform === "win32" && fs.existsSync(current) ? current : old;
}

const OFF = "O Cenaria não está aberto ou o controle está desligado. Peça para a pessoa abrir o Cenaria e marcar, no menu Cenaria, \"Deixar o Claude Desktop controlar\".";

function ask(cmd, args) {
  return new Promise((resolve, reject) => {
    let info;
    try { info = JSON.parse(fs.readFileSync(infoPath(), "utf8")); } catch { return reject(new Error(OFF)); }
    const sock = net.connect({ host: "127.0.0.1", port: info.port });
    const chunks = [];
    let done = false;
    const end = (fn, v) => { if (!done) { done = true; sock.destroy(); fn(v); } };
    sock.setTimeout(TIMEOUT_MS, () => end(reject, new Error("O Cenaria não respondeu a tempo.")));
    sock.on("connect", () => sock.write(JSON.stringify({ token: info.token, id: 1, cmd, args }) + "\n"));
    sock.on("data", (d) => {
      chunks.push(d);
      if (d.includes(10)) {
        let msg;
        try { msg = JSON.parse(Buffer.concat(chunks).toString("utf8")); } catch { return end(reject, new Error("Resposta inválida do Cenaria.")); }
        msg.ok ? end(resolve, msg.result) : end(reject, new Error(msg.error));
      }
    });
    sock.on("error", () => end(reject, new Error(OFF)));
    sock.on("close", () => end(reject, new Error("O Cenaria fechou a conexão.")));
  });
}

// ---------------------------------------------------------------- ferramentas
// As definições são as mesmas do chat dentro do app: a fonte é app/data/claude_tools.json, copiada
// para cá ao empacotar.
const DEFS = JSON.parse(fs.readFileSync([path.join(__dirname, "tools.json"), path.join(__dirname, "../../app/data/claude_tools.json")].find((p) => fs.existsSync(p)), "utf8"));
const TOOLS = DEFS.tools;
const INSTRUCTIONS = DEFS.instructions;

async function call(name, args) {
  if (!TOOLS.some((t) => t.name === name)) throw new Error("Ferramenta desconhecida: " + name);
  const r = await ask(name, args || {});
  if (name === "ver_imagem") {
    return [{ type: "image", data: r.jpeg_base64, mimeType: "image/jpeg" }, { type: "text", text: `Cena ${r.cena}, ${r.t} s, vista ${r.vista}.` }];
  }
  return [{ type: "text", text: typeof r === "string" ? r : JSON.stringify(r) }];
}

async function handle(m) {
  switch (m.method) {
    case "initialize": {
      const asked = m.params && m.params.protocolVersion;
      return { protocolVersion: PROTOCOLS.includes(asked) ? asked : PROTOCOLS[0], capabilities: { tools: {} },
        serverInfo: { name: "cenaria", title: "Cenaria", version: VERSION }, instructions: INSTRUCTIONS };
    }
    case "ping": return {};
    case "tools/list":
      return { tools: TOOLS.map(({ ro, destructive, ...t }) => ({ ...t, annotations: { title: t.title, readOnlyHint: !!ro, destructiveHint: !!destructive, openWorldHint: false } })) };
    case "tools/call":
      try { return { content: await call(m.params.name, m.params.arguments) }; }
      catch (e) { return { content: [{ type: "text", text: e.message }], isError: true }; }
    default: throw Object.assign(new Error("Método desconhecido: " + m.method), { code: -32601 });
  }
}

const send = (o) => process.stdout.write(JSON.stringify({ jsonrpc: "2.0", ...o }) + "\n");
let pending = 0, closed = false;
const bye = () => { if (closed && pending === 0) process.exit(0); };
const rl = readline.createInterface({ input: process.stdin });
rl.on("line", async (line) => {
  if (!line.trim()) return;
  let m;
  try { m = JSON.parse(line); } catch { return send({ id: null, error: { code: -32700, message: "JSON inválido" } }); }
  if (m.id === undefined || !m.method) return; // notificações e respostas
  pending++;
  try { send({ id: m.id, result: await handle(m) }); }
  catch (e) { send({ id: m.id, error: { code: e.code || -32603, message: e.message } }); }
  pending--;
  bye();
});
rl.on("close", () => { closed = true; bye(); });
