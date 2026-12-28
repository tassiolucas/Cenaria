# IA no Cenaria

O app pede um objeto em texto e ele aparece na cena. Quem faz o trabalho é um serviço pequeno
que roda no seu servidor (SpaceCloud): ele pede a um modelo (Claude ou OpenAI, com o seu token)
um script de Blender, roda o Blender sem interface e devolve o `.glb`.

```
iPad (Gerar com IA) ──HTTPS──> serviço cenaria-ia ──> Claude/OpenAI (script bpy)
        ^                            │
        └────────── .glb <── Blender (bpy) no contêiner
```

## Claude direto (sem servidor)

Desde a v0.5 o app também fala direto com a API da Anthropic (`POST https://api.anthropic.com/v1/messages`).
Em **Criar com IA**, escolha "Claude direto" e cole a chave da API (criada em console.anthropic.com, em API Keys).

- O Claude devolve um JSON com formas simples (caixa, esfera, cilindro, cone, cápsula), em metros, e o app monta o objeto.
- A resposta é validada na entrada (`AiPanel.parse_model`): só formas conhecidas, números finitos e dentro de limites, no máximo 80 partes.
- O objeto fica salvo dentro do projeto (`shape: "parts"`), sem arquivo .glb.
- Modelo padrão: `claude-sonnet-5-6` (dá para trocar no campo Modelo).
- Onde a chave fica: ver "Onde ficam as chaves", abaixo.

O caminho com servidor e Blender, descrito abaixo, continua valendo para modelos mais ricos.

## Chat com o Claude (botão Claude, no alto)

Painel de conversa ao lado da cena, em iPad, Android e computador. O Claude usa os mesmos 14 comandos do
conector do Claude Desktop (`app/data/claude_tools.json` define, `remote_control.gd` executa): vê a cena,
cria, anima, comenta. Cada ação é um passo do histórico.

- Usa a API com a chave da pessoa. Login do plano dentro de app de terceiros não é permitido; os planos Max
  incluem créditos mensais de API, que precisam ser resgatados.
- Modelos: Opus 5.6 (padrão) e Sonnet 5.6. Trocar de modelo começa uma conversa nova.
- A API confere se o começo da conversa não mudou. Por isso `ClaudeChat` guarda cada mensagem em texto e
  devolve a resposta byte a byte, sem passar pelo JSON do Godot.
- O gasto mostrado é uma estimativa pelos preços de dez/2026 em `ClaudeChat.PRICES`.
- Teste: `app/tests/chat.sh <godot>`, pela tela, contra uma API de mentira que imita essas regras.

## Onde ficam as chaves

| Onde | Como |
|---|---|
| iPad | Keychain, só neste aparelho (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`). A chave que estava em `settings.cfg` migra na primeira leitura e sai do arquivo |
| Computador e Android | `user://settings.cfg`, sem criptografia. Pendência: Credential Manager e Keystore (#1) |

## Subir no SpaceCloud

```
cd server
CENARIA_KEY=<uma senha longa só sua> docker compose up -d --build
```

Publique a porta 8787 por HTTPS no proxy reverso (o iOS não aceita HTTP puro).

## No app

＋ Adicionar › Gerar com IA…: endereço do servidor, chave de acesso (a `CENARIA_KEY`), provedor e token.
O provedor "Demonstração" não usa IA: devolve uma cadeira pronta e serve para testar a conexão.

## Segurança

- O token do provedor fica no aparelho e viaja só para o seu servidor, que o usa na memória e não grava
  nem escreve em log.
- O script gerado passa por uma checagem simples (imports e chamadas proibidas) e roda num processo
  separado com tempo limite. O isolamento de verdade é o contêiner: usuário sem privilégios, disco só
  de leitura, sem capacidades. Não exponha o serviço sem a chave de acesso.
