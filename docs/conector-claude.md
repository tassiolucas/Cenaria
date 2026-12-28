# Conector do Claude Desktop

Liga o Claude Desktop ao Cenaria aberto no mesmo computador. Quem conversa é o Claude Desktop, com o
plano da pessoa (Pro, Max...): o Cenaria não usa chave de API nem vê o login. Isso segue a regra da
Anthropic, que não permite a um app de terceiros oferecer login do Claude nem usar as credenciais do plano.

```
Claude Desktop ──stdio (MCP)──> conector (cenaria.mcpb, Node) ──127.0.0.1 + senha──> Cenaria
```

## Usar

1. No Cenaria: menu Cenaria › **Instalar o conector no Claude Desktop…** (abre o `cenaria.mcpb`, que o instalador põe ao lado do programa) e confirme no Claude Desktop.
2. Confira que **Deixar o Claude Desktop controlar** está marcado no menu. A escolha fica guardada.
3. Converse no Claude Desktop: "olhe a cena do Cenaria e proponha três enquadramentos".

## Ferramentas

`ver_projeto`, `ver_imagem` (câmera, de cima ou livre), `ver_roteiro`, `criar_objeto`, `criar_elemento`,
`editar_elemento`, `animar_elemento`, `descrever_elemento`, `apagar_elemento`, `criar_cena`, `editar_cena`,
`apagar_cena`, `regras_do_filme`, `desfazer`. Definições em `conector/server/index.js`; comandos do lado do
app em `app/scripts/editor/remote_control.gd`.

- Cada comando vira um passo do histórico: Desfazer volta.
- Comando inválido não muda nada (a lista de keyframes entra inteira ou não entra).
- Nada é específico de um modelo de vídeo: o roteiro serve de base para qualquer um.

## Segurança

- Desligado até a pessoa ligar. Só escuta em 127.0.0.1, em porta sorteada, com senha sorteada a cada vez.
- Porta e senha ficam em `conector.json`, na pasta de dados do app, e somem ao desligar ou fechar.
- Não há comando para abrir, salvar ou apagar arquivos, nem para gravar vídeo.

## Testar

`conector/testar.sh <godot>` abre o app e roda o cliente oficial do MCP contra ele (também no CI).

## Limites

- Só no computador. No iPad, o Claude só alcança conectores publicados na internet (HTTPS).
