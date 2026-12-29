// Prova de ponta a ponta: o cliente oficial do MCP fala com o conector, que comanda um Cenaria aberto
// com a cena do Raffi (godot ... -- --conector raffi). Uso: node test.mjs [pasta para as fotos]
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import fs from "node:fs";
import net from "node:net";
import { fileURLToPath } from "node:url";

const out = process.argv[2];
const env = { ...process.env };
const start = async () => {
  const c = new Client({ name: "prova", version: "1" });
  await c.connect(new StdioClientTransport({ command: "node", args: [fileURLToPath(new URL("./server/index.js", import.meta.url))], env }));
  return c;
};
const c = await start();
let bad = 0;
const ok = (v, what) => { console.log((v ? "CONECTOR ok: " : "CONECTOR FALHA: ") + what); if (!v) bad++; };
const tool = async (name, args = {}) => { const r = await c.callTool({ name, arguments: args }); return { err: !!r.isError, text: r.content.find((x) => x.type === "text")?.text ?? "", img: r.content.find((x) => x.type === "image") }; };
const project = async () => JSON.parse((await tool("ver_projeto")).text);
const find = (p, s, title) => p.scenes[s].elements.find((e) => e.title === title);

const { tools } = await c.listTools();
ok(tools.length === 14 && c.getInstructions().length > 100, `${tools.length} ferramentas listadas pelo cliente oficial`);
const p0 = await project();
ok(p0.scenes.length === 1 && find(p0, 0, "Barco")?.keyframes.length > 1, "lê o projeto: cena, elementos e keyframes");
const boat = find(p0, 0, "Barco");

let r = await tool("criar_objeto", { title: "Boia", pos: [2, 0, -6], parts: [
  { shape: "cylinder", size: [0.8, 0.4, 0.8], pos: [0, 0.2, 0], color: "#e04030" }, { shape: "cone", size: [0.5, 0.9, 0.5], pos: [0, 0.8, 0], color: "#ffffff" }] });
const buoy = r.err ? null : JSON.parse(r.text).id;
ok(!r.err && JSON.parse(r.text).parts === 2, "cria um objeto com partes");
r = await tool("animar_elemento", { id: buoy, keyframes: [{ t: 0, pos: [2, 0, -6] }, { t: 2, pos: [2, 0.4, -6], note: "a boia sobe com a onda" }, { t: 4, pos: [2, 0, -6] }] });
let p = await project();
ok(!r.err && find(p, 0, "Boia").keyframes.length === 3 && find(p, 0, "Boia").keyframes[1].note === "a boia sobe com a onda", "anima com keyframes e comentário");
r = await tool("editar_elemento", { id: buoy, pos: [9, 0, 0] });
ok(r.err && r.text.includes("animar_elemento"), "mover elemento animado pelo caminho errado explica o certo");
r = await tool("descrever_elemento", { id: buoy, desc: "boia de sinalização", never: "luz piscando" });
r = await tool("ver_roteiro");
ok(r.text.includes("boia de sinalização") && r.text.includes("luz piscando") && r.text.includes("a boia sobe com a onda"), "roteiro traz a ficha e o comentário novos");

r = await tool("editar_elemento", { id: buoy, hidden: true });
p = await project();
const gone = !(await tool("ver_roteiro")).text.includes("a boia sobe com a onda");
await tool("editar_elemento", { id: buoy, hidden: false });
ok(!r.err && find(p, 0, "Boia").hidden === true && gone && !find(await project(), 0, "Boia").hidden, "esconde da cena e do roteiro, e mostra de novo");

r = await tool("criar_elemento", { kind: "camera", title: "Câmera B", pos: [6, 2, 2], look_at: [2, 0.5, -6], lens: 50, records: true });
const camB = JSON.parse(r.text).id;
const a = await tool("ver_imagem", { t: 2 });
const b = await tool("ver_imagem", { t: 2, vista: "cima", centro: [2, 0, -4], largura: 16 });
ok(a.img?.mimeType === "image/jpeg" && a.img.data.length > 8000 && b.img?.data.length > 8000 && a.img.data !== b.img.data, "fotografa pela câmera e de cima");
if (out) { fs.writeFileSync(out + "/conector_camera.jpg", Buffer.from(a.img.data, "base64")); fs.writeFileSync(out + "/conector_cima.jpg", Buffer.from(b.img.data, "base64")); }

r = await tool("criar_cena", { duration: 3, note: "o barco encosta" });
p = await project();
ok(!r.err && p.scenes.length === 2 && p.scenes[1].duration === 3 && p.scenes[1].note === "o barco encosta", "cria cena com duração e descrição");
r = await tool("animar_elemento", { cena: 2, id: boat.id, keyframes: [{ t: 0 }, { t: 9 }] });
p = await project();
ok(r.err && !find(p, 1, "Barco").keyframes, "keyframe fora da cena recusa a lista inteira");
for (const [name, args, what] of [["criar_objeto", { title: "x", parts: [{ shape: "dragao", size: [1, 1, 1], pos: [0, 0, 0], color: "#000000" }] }, "forma desconhecida"],
  ["apagar_elemento", { id: "nao-existe" }, "id inexistente"], ["editar_cena", { cena: 99, duration: 3 }, "cena inexistente"], ["editar_elemento", { id: camB, pos: [1, 2] }, "posição incompleta"]]) {
  r = await tool(name, args); ok(r.err && r.text.length > 5, "recusa " + what + ": " + r.text);
}
await tool("apagar_cena", { cena: 2 });
await tool("apagar_elemento", { cena: 1, id: buoy });
p = await project();
ok(p.scenes.length === 1 && !find(p, 0, "Boia"), "apaga cena e elemento");
await tool("desfazer");
p = await project();
ok(!!find(p, 0, "Boia") && find(p, 0, "Boia").keyframes.length === 3, "desfazer traz o elemento de volta com a animação");
ok(JSON.stringify(find(p, 0, "Barco")) === JSON.stringify(boat), "o que não foi pedido (o barco) não mudou");

// sem a senha certa a porta fecha sem responder
const info = JSON.parse(fs.readFileSync(process.env.CENARIA_CONECTOR, "utf8"));
const reply = await new Promise((res) => { let s = ""; const k = net.connect(info.port, "127.0.0.1", () => k.write(JSON.stringify({ token: "errada", id: 1, cmd: "ver_projeto", args: {} }) + "\n")); k.on("data", (d) => (s += d)); k.on("close", () => res(s)); k.on("error", () => res(s)); });
ok(reply === "", "senha errada: a porta fecha sem responder");
await c.close();
env.CENARIA_CONECTOR = "/nao/existe.json";
const c2 = await start();
const off = await c2.callTool({ name: "ver_projeto", arguments: {} });
ok(off.isError && off.content[0].text.includes("menu Cenaria"), "com o app fechado, explica como ligar");
await c2.close();
console.log("CONECTOR fim");
process.exit(bad ? 1 : 0);
